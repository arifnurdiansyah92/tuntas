import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useStore } from 'vuex';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import ConversationApi from 'dashboard/api/inbox/conversation';
import { setContacts } from 'dashboard/store/modules/conversations/helpers/actionHelpers';
import { initOnEvents } from 'shared/helpers/AudioNotificationHelper';

// "Calls": a chat that needs a human rings until someone opens it. A conversation calls when it is open, no human has
// replied yet, the customer has been waiting since a known time (a new chat in an inbox without Tuntas AI, or a Tuntas
// AI handoff), it is unassigned or assigned to the current agent, and no agent has opened it since the wait started.
// Later customer messages in a chat a human already answered use the regular message alert instead.
export const CALL_SOUND_URL = '/audio/dashboard/call.mp3';
// The call sound (a deadline alarm: groups of five rising beeps at 2.6-3.4 kHz, 3.2 s) restarts as soon as it ends.
export const RING_INTERVAL_MS = 3200;
const TITLE_FLASH_MS = 1500;

const callKey = conversation =>
  `${conversation.id}:${conversation.waiting_since}`;

// Shared by every component in this tab: calls the agent silenced or opened, and whether the browser blocked sound.
const mutedKeys = ref(new Set());
const openedKeys = ref(new Set());
const soundBlocked = ref(false);
// One clock for every wait timer on screen; it ticks only while calls are waiting.
const nowMs = ref(Date.now());
// Inline call strips on screen (the conversation pane); the floating strip only shows when there is none.
const inlineStripCount = ref(0);
// Waiting chats fetched on their own (open, unassigned or mine), so a call survives the list resetting its store when
// the agent switches tabs. The store's copy of a conversation, when present, is fresher and wins.
const fetchedWaitingChats = ref([]);

export const useQueueCallStripSlot = () => ({
  inlineStripCount,
  registerInlineStrip: () => {
    inlineStripCount.value += 1;
    return () => {
      inlineStripCount.value -= 1;
    };
  },
});

export const isQueueCalling = (conversation, currentUserId) => {
  if (!conversation || conversation.status !== 'open') return false;
  if (conversation.first_reply_created_at) return false;
  const waitingSince = conversation.waiting_since || 0;
  if (!waitingSince) return false;
  const assignee = conversation.meta?.assignee;
  const assignedToSomeoneElse =
    assignee &&
    conversation.meta?.assignee_type !== 'AgentBot' &&
    assignee.id !== currentUserId;
  if (assignedToSomeoneElse) return false;
  return (conversation.agent_last_seen_at || 0) < waitingSince;
};

// The conversation number shown as a queue ticket: at least three digits, so the list column lines up.
export const formatQueueNumber = displayId =>
  `#${String(displayId ?? '').padStart(3, '0')}`;

// True when the latest message that is not an activity came from a Tuntas AI assistant, which is what a handoff leaves.
export const isHandedOffByAI = conversation =>
  conversation?.last_non_activity_message?.sender_type === 'Captain::Assistant';

export const waitingSeconds = (conversation, atMs = Date.now()) =>
  Math.max(0, Math.floor(atMs / 1000) - (conversation?.waiting_since || 0));

// "02:14" under an hour, "1:05:09" above it.
export const formatWait = seconds => {
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const secs = seconds % 60;
  const pad = value => String(value).padStart(2, '0');
  return hours
    ? `${hours}:${pad(minutes)}:${pad(secs)}`
    : `${pad(minutes)}:${pad(secs)}`;
};

export function useQueueCalls() {
  const conversations = useMapGetter('getAllConversations');
  const currentUser = useMapGetter('getCurrentUser');

  const sourceChats = computed(() => {
    const byId = new Map(
      fetchedWaitingChats.value.map(conversation => [
        conversation.id,
        conversation,
      ])
    );
    (conversations.value || []).forEach(conversation =>
      byId.set(conversation.id, conversation)
    );
    return [...byId.values()];
  });

  const calls = computed(() =>
    sourceChats.value
      .filter(
        conversation =>
          isQueueCalling(conversation, currentUser.value?.id) &&
          !openedKeys.value.has(callKey(conversation))
      )
      .sort((a, b) => a.waiting_since - b.waiting_since)
  );
  const callingIds = computed(() => new Set(calls.value.map(({ id }) => id)));
  const ringingCalls = computed(() =>
    calls.value.filter(
      conversation => !mutedKeys.value.has(callKey(conversation))
    )
  );

  const isCalled = conversation => callingIds.value.has(conversation?.id);
  const isMuted = conversation => mutedKeys.value.has(callKey(conversation));
  const muteCall = conversation => {
    mutedKeys.value = new Set(mutedKeys.value).add(callKey(conversation));
  };
  const markOpened = conversation => {
    if (!conversation?.id || !conversation.waiting_since) return;
    openedKeys.value = new Set(openedKeys.value).add(callKey(conversation));
  };

  return {
    calls,
    ringingCalls,
    isCalled,
    isMuted,
    muteCall,
    markOpened,
    soundBlocked,
    nowMs,
  };
}

// Mounted once, in the dashboard layout: rings while calls are waiting, flashes the tab title while the tab is in the
// background, and answers the call of a chat the agent is looking at.
export function useQueueCallRinger() {
  const store = useStore();
  const { calls, ringingCalls, markOpened } = useQueueCalls();
  const storeConversations = useMapGetter('getAllConversations');
  const { uiSettings } = useUISettings();
  const selectedChat = useMapGetter('getSelectedChat');
  const currentUser = useMapGetter('getCurrentUser');
  const ringEnabled = computed(
    () => uiSettings.value?.call_ring_enabled !== false
  );

  let audio = null;
  let ringTimer = null;
  let clockTimer = null;
  let refreshTimer = null;
  let reloadTimeout = null;
  let titleTimer = null;
  let baseTitle = '';
  let flashOn = false;

  const ring = async () => {
    audio = audio || new Audio(CALL_SOUND_URL);
    audio.volume = 1;
    audio.currentTime = 0;
    try {
      await audio.play();
      soundBlocked.value = false;
    } catch (error) {
      if (error?.name === 'NotAllowedError') soundBlocked.value = true;
    }
  };
  const stopRinging = () => {
    clearInterval(ringTimer);
    ringTimer = null;
    if (audio) audio.pause();
  };
  const startRinging = () => {
    if (ringTimer) return;
    ring();
    ringTimer = setInterval(ring, RING_INTERVAL_MS);
  };

  const flashTitle = () => {
    flashOn = !flashOn;
    if (!flashOn) {
      document.title = baseTitle;
      return;
    }
    const count = calls.value.length;
    const first = calls.value[0];
    const name = first?.meta?.sender?.name || '';
    document.title =
      count > 1 ? `(${count}) ${name} +${count - 1}` : `(1) ${name}`;
  };
  const stopFlash = () => {
    clearInterval(titleTimer);
    titleTimer = null;
    if (flashOn) document.title = baseTitle;
    flashOn = false;
  };
  const startFlash = () => {
    if (titleTimer) return;
    baseTitle = document.title;
    titleTimer = setInterval(flashTitle, TITLE_FLASH_MS);
  };
  const syncFlash = () => {
    if (calls.value.length && document.hidden) startFlash();
    else stopFlash();
  };

  // The chat on screen in a visible tab is answered: its agent is already looking at it.
  const answerVisibleChat = () => {
    const chat = selectedChat.value;
    if (!chat?.id || document.hidden) return;
    if (isQueueCalling(chat, currentUser.value?.id)) markOpened(chat);
  };

  // Browsers block sound until the first interaction with the page; ring as soon as the agent clicks or types.
  const onFirstInteraction = () => {
    if (soundBlocked.value && ringingCalls.value.length && ringEnabled.value) {
      ring();
    }
  };
  const onVisibilityChange = () => {
    answerVisibleChat();
    syncFlash();
  };

  // Chats already waiting (open, unassigned or mine), loaded on start, after the list resets and every two minutes.
  const loadWaitingChats = async () => {
    try {
      const responses = await Promise.all(
        ['unassigned', 'me'].map(assigneeType =>
          ConversationApi.get({ status: 'open', assigneeType, page: 1 })
        )
      );
      const conversations = responses.flatMap(
        response => response.data?.data?.payload || []
      );
      fetchedWaitingChats.value = conversations;
      if (conversations.length) setContacts(store.commit, conversations);
    } catch (error) {
      // The conversation lists load these chats too; calls start from there.
    }
  };

  watch(
    [() => ringingCalls.value.length, ringEnabled],
    ([count, enabled]) => {
      if (count && enabled) startRinging();
      else stopRinging();
    },
    { immediate: true }
  );
  watch(
    () => calls.value.length,
    count => {
      syncFlash();
      if (count && !clockTimer) {
        nowMs.value = Date.now();
        clockTimer = setInterval(() => {
          nowMs.value = Date.now();
        }, 1000);
      } else if (!count) {
        clearInterval(clockTimer);
        clearInterval(refreshTimer);
        clearTimeout(reloadTimeout);
        clockTimer = null;
      }
    },
    { immediate: true }
  );
  watch(
    [() => selectedChat.value?.id, () => calls.value.length],
    answerVisibleChat,
    { immediate: true }
  );

  // Switching list tabs empties the store before it loads the new tab; reload the waiting chats once it has.
  watch(
    () => storeConversations.value?.length || 0,
    (length, previous) => {
      if (length || !previous) return;
      clearTimeout(reloadTimeout);
      reloadTimeout = setTimeout(loadWaitingChats, 1000);
    }
  );

  onMounted(() => {
    refreshTimer = setInterval(loadWaitingChats, 120000);
    initOnEvents.forEach(event =>
      document.addEventListener(event, onFirstInteraction, { passive: true })
    );
    document.addEventListener('visibilitychange', onVisibilityChange);
    loadWaitingChats();
  });
  onBeforeUnmount(() => {
    stopRinging();
    stopFlash();
    clearInterval(clockTimer);
    initOnEvents.forEach(event =>
      document.removeEventListener(event, onFirstInteraction)
    );
    document.removeEventListener('visibilitychange', onVisibilityChange);
  });

  return { ring };
}
