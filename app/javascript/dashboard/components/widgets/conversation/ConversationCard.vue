<script setup>
// A row of the conversation list, set as a queue (Antrean Loket): the conversation number sits in its own column with
// the channel under it, a chat waiting for a human shows its number on the counter display and its wait in amber,
// and one line of badges says who has the chat.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { getLastMessage } from 'dashboard/helper/conversationHelper';
import { useMapGetter } from 'dashboard/composables/store';
import {
  useQueueCalls,
  formatQueueNumber,
  formatWait,
  isHandedOffByAI,
  waitingSeconds,
} from 'dashboard/composables/useQueueCalls';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import MessagePreview from './MessagePreview.vue';
import TimeAgo from 'dashboard/components/ui/TimeAgo.vue';
import CardLabels from './conversationCardComponents/CardLabels.vue';
import CardPriorityIcon from 'dashboard/components-next/Conversation/ConversationCard/CardPriorityIcon.vue';
import UnreadBadge from 'dashboard/components-next/Conversation/ConversationCard/UnreadBadge.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import VoiceCallStatus from './VoiceCallStatus.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';

const props = defineProps({
  chat: { type: Object, required: true },
  currentContact: { type: Object, required: true },
  assignee: { type: Object, default: () => ({}) },
  inbox: { type: Object, default: () => ({}) },
  selected: { type: Boolean, default: false },
  isActiveChat: { type: Boolean, default: false },
  showAssignee: { type: Boolean, default: false },
  showInboxName: { type: Boolean, default: false },
  hideThumbnail: { type: Boolean, default: false },
  compact: { type: Boolean, default: false },
});

const emit = defineEmits([
  'click',
  'contextmenu',
  'selectConversation',
  'deSelectConversation',
]);

const { t } = useI18n();
const currentUser = useMapGetter('getCurrentUser');
const { isCalled, nowMs } = useQueueCalls();

const hovered = ref(false);

const unreadCount = computed(() => props.chat.unread_count);
const hasUnread = computed(() => unreadCount.value > 0);
const lastMessageInChat = computed(() => getLastMessage(props.chat));
const queueNumber = computed(() => formatQueueNumber(props.chat.id));
const called = computed(() => isCalled(props.chat));
const isResolved = computed(() => props.chat.status === 'resolved');
const waitText = computed(() =>
  t('CHAT_LIST.WAITING', {
    time: formatWait(waitingSeconds(props.chat, nowMs.value)),
  })
);

const CHANNEL_LABEL_KEYS = {
  'Channel::WebWidget': 'WEBSITE',
  'Channel::Whatsapp': 'WHATSAPP',
  'Channel::FacebookPage': 'MESSENGER',
  'Channel::Instagram': 'INSTAGRAM',
  'Channel::Telegram': 'TELEGRAM',
  'Channel::Line': 'LINE',
  'Channel::Email': 'EMAIL',
  'Channel::Sms': 'SMS',
  'Channel::Api': 'API',
  'Channel::TwitterProfile': 'X',
  'Channel::Tiktok': 'TIKTOK',
};
const channelLabel = computed(() => {
  const { channel_type: channelType, medium, name } = props.inbox || {};
  if (channelType === 'Channel::TwilioSms') {
    return t(
      `CHAT_LIST.CHANNEL_LABEL.${medium === 'whatsapp' ? 'WHATSAPP' : 'SMS'}`
    );
  }
  const key = CHANNEL_LABEL_KEYS[channelType];
  return key ? t(`CHAT_LIST.CHANNEL_LABEL.${key}`) : name || '';
});

const voiceCallData = computed(() => {
  const last = lastMessageInChat.value;
  if (last?.content_type !== 'voice_call' || !last.call) {
    return { status: null, direction: null };
  }
  return {
    status: last.call.status,
    direction: last.call.direction === 'outgoing' ? 'outbound' : 'inbound',
  };
});

const isAgentBotAssignee = computed(
  () => props.chat?.meta?.assignee_type === 'AgentBot'
);
const assigneeName = computed(
  () => props.assignee?.name || props.chat?.meta?.assignee?.name || ''
);
const isAssignedToMe = computed(
  () =>
    !isAgentBotAssignee.value &&
    !!props.chat?.meta?.assignee &&
    props.chat.meta.assignee.id === currentUser.value?.id
);

// Who has the chat, said once: Tuntas AI while it handles the chat, the handoff while the chat calls, then the agent.
// The assignee only shows where the list mixes assignees (the "all" filter, custom views); "mine" and "unassigned"
// already say it.
const badges = computed(() => {
  const list = [];
  if (props.chat.status === 'pending') {
    list.push({
      key: 'ai',
      style: 'muted',
      icon: 'i-lucide-sparkles',
      label: t('CHAT_LIST.CARD_STATUS.AI_HANDLING'),
    });
    return list;
  }
  if (called.value && isHandedOffByAI(props.chat)) {
    list.push({
      key: 'handoff',
      style: 'outline',
      icon: 'i-lucide-sparkles',
      label: t('CHAT_LIST.CARD_STATUS.HANDED_OFF'),
    });
  }
  if (!props.showAssignee) return list;
  if (isAssignedToMe.value) {
    list.push({
      key: 'assignee',
      style: 'outline',
      icon: 'i-lucide-user-round',
      label: t('CHAT_LIST.CARD_STATUS.ASSIGNED_TO_YOU'),
    });
  } else if (assigneeName.value) {
    list.push({
      key: 'assignee',
      style: 'outline',
      icon: isAgentBotAssignee.value ? 'i-lucide-bot' : 'i-lucide-user-round',
      label: assigneeName.value,
    });
  } else if (props.chat.status === 'open') {
    list.push({
      key: 'unassigned',
      style: 'dashed',
      icon: '',
      label: t('CHAT_LIST.CARD_STATUS.UNASSIGNED'),
    });
  }
  return list;
});

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !props.currentContact?.blocked
);
const hasLabels = computed(() => props.chat.labels?.length > 0);

const BADGE_STYLES = {
  muted: 'bg-n-slate-3 text-n-slate-12 border-transparent',
  outline: 'bg-n-solid-1 text-n-slate-12 border-n-strong',
  dashed: 'text-n-slate-11 border-dashed border-n-slate-8',
};

const messagePreviewClass = computed(() => [
  hasUnread.value ? 'font-medium text-n-slate-12' : 'text-n-slate-11',
]);

const onSelectConversation = checked => {
  if (checked) {
    emit('selectConversation', props.chat.id, props.inbox.id);
  } else {
    emit('deSelectConversation', props.chat.id, props.inbox.id);
  }
};

const selectedModel = computed({
  get: () => props.selected,
  set: value => onSelectConversation(value),
});

watch(
  () => props.chat.id,
  () => {
    hovered.value = false;
  }
);
</script>

<template>
  <div
    class="conversation relative w-full max-w-full cursor-pointer"
    :class="[
      { active: isActiveChat, selected },
      compact ? 'px-0 py-0' : 'px-1.5 py-px',
    ]"
    @click="$emit('click', $event)"
    @contextmenu="$emit('contextmenu', $event)"
  >
    <div
      class="flex items-start gap-3 rounded-lg transition-colors duration-150"
      :class="[
        compact ? 'px-2 py-2.5' : 'ps-2.5 pe-2 py-3',
        isActiveChat
          ? 'bg-n-slate-3'
          : selected
            ? 'bg-n-blue-2'
            : 'hover:bg-n-slate-2',
      ]"
    >
      <div
        class="relative flex flex-col items-start flex-none gap-0.5"
        :class="compact ? 'w-12' : 'w-[3.75rem]'"
        :title="inbox.name"
        @mouseenter="hovered = !hideThumbnail"
        @mouseleave="hovered = false"
      >
        <label
          v-if="!hideThumbnail && (hovered || selected)"
          class="flex items-center h-6 cursor-pointer"
          @click.stop
        >
          <Checkbox v-model="selectedModel" />
        </label>
        <span
          v-else
          class="font-mono font-medium tabular-nums whitespace-nowrap"
          :class="[
            compact ? 'text-sm leading-5' : 'text-lg leading-6',
            called
              ? '-mx-1 px-1 rounded-md bg-n-display text-n-called font-semibold dark:ring-1 dark:ring-n-called-border'
              : isResolved
                ? 'text-n-slate-10'
                : 'text-n-slate-12',
          ]"
        >
          {{ queueNumber }}
        </span>
        <span
          v-if="showInboxName"
          class="max-w-full text-xs leading-4 text-n-slate-11 truncate"
        >
          {{ channelLabel }}
        </span>
      </div>

      <div class="flex-1 min-w-0">
        <div class="flex items-center gap-2 min-w-0">
          <h4
            class="flex-1 min-w-0 my-0 text-sm leading-5 truncate text-n-slate-12"
            :class="hasUnread ? 'font-semibold' : 'font-medium'"
          >
            {{ currentContact.name }}
          </h4>
          <span
            v-if="called"
            class="inline-flex items-center flex-none gap-1 text-xs font-medium leading-4 text-n-called-text tabular-nums"
          >
            <Icon icon="i-lucide-bell-ring" class="size-3.5 text-n-called" />
            {{ waitText }}
          </span>
          <span
            v-else
            class="flex-none text-xs leading-4 text-n-slate-10 tabular-nums"
          >
            <TimeAgo
              :last-activity-timestamp="chat.timestamp"
              :created-at-timestamp="chat.created_at"
              :conversation-id="chat.id"
              last-activity-only
            />
          </span>
        </div>

        <div class="flex items-center gap-2 min-w-0 mt-0.5">
          <VoiceCallStatus
            v-if="voiceCallData.status"
            key="voice-status-row"
            class="flex-1 min-w-0"
            :status="voiceCallData.status"
            :direction="voiceCallData.direction"
            :message-preview-class="messagePreviewClass"
          />
          <MessagePreview
            v-else-if="lastMessageInChat"
            key="message-preview"
            :message="lastMessageInChat"
            class="flex-1 min-w-0 my-0 text-[0.8125rem] leading-5 h-5"
            :class="messagePreviewClass"
          />
          <p
            v-else
            key="no-messages"
            class="flex-1 min-w-0 my-0 overflow-hidden text-[0.8125rem] leading-5 h-5 text-n-slate-11 text-ellipsis whitespace-nowrap"
          >
            {{ $t('CHAT_LIST.NO_MESSAGES') }}
          </p>
          <UnreadBadge
            v-if="hasUnread"
            :count="unreadCount"
            class="flex-none"
          />
        </div>

        <div
          v-if="badges.length || hasLabels || hasSlaPolicyId || chat.priority"
          class="flex flex-wrap items-center gap-1 mt-2"
        >
          <span
            v-for="badge in badges"
            :key="badge.key"
            class="inline-flex items-center gap-1 h-[1.375rem] px-1.5 max-w-full rounded-md border text-xs font-medium leading-4 whitespace-nowrap"
            :class="BADGE_STYLES[badge.style]"
          >
            <Icon
              v-if="badge.icon"
              :icon="badge.icon"
              class="size-3 flex-none"
              :class="
                badge.key === 'ai' || badge.key === 'handoff'
                  ? 'text-n-blue-11'
                  : 'text-n-slate-11'
              "
            />
            <span class="truncate">{{ badge.label }}</span>
          </span>
          <CardPriorityIcon
            :priority="chat.priority"
            class="flex-shrink-0 !size-3.5"
          />
          <CardLabels
            v-if="hasLabels || hasSlaPolicyId"
            :conversation-labels="chat.labels"
            class="flex-1 min-w-0 !m-0"
          >
            <template v-if="hasSlaPolicyId" #before>
              <SLACardLabel :chat="chat" class="ltr:mr-1 rtl:ml-1" />
            </template>
          </CardLabels>
        </div>
      </div>
    </div>
  </div>
</template>
