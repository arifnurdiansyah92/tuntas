<script setup>
import { computed, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore } from 'vuex';
import { useElementSize } from '@vueuse/core';
import BackButton from '../BackButton.vue';
import InboxName from '../InboxName.vue';
import MoreActions from './MoreActions.vue';
import Avatar from 'next/avatar/Avatar.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import ConversationCallButton from './ConversationCallButton.vue';
import wootConstants from 'dashboard/constants/globals';
import { conversationListPageURL } from 'dashboard/helper/URLHelper';
import { snoozedReopenTime } from 'dashboard/helper/snoozeHelpers';
import { useInbox } from 'dashboard/composables/useInbox';
import { useAlert } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { formatQueueNumber } from 'dashboard/composables/useQueueCalls';
import { useTakeOver } from 'dashboard/composables/useTakeOver';
import { useMapGetter } from 'dashboard/composables/store';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  chat: {
    type: Object,
    default: () => ({}),
  },
  showBackButton: {
    type: Boolean,
    default: false,
  },
});

const { t } = useI18n();
const store = useStore();
const route = useRoute();
const conversationHeader = ref(null);
const { width } = useElementSize(conversationHeader);
const { isAWebWidgetInbox } = useInbox();

const currentChat = computed(() => store.getters.getSelectedChat);
const accountId = computed(() => store.getters.getCurrentAccountId);

const chatMetadata = computed(() => props.chat.meta);

const backButtonUrl = computed(() => {
  const {
    params: { inbox_id: inboxId, label, teamId, id: customViewId },
    name,
  } = route;

  const conversationTypeMap = {
    conversation_through_mentions: 'mention',
    conversation_through_participating: 'participating',
    conversation_through_unattended: 'unattended',
  };
  return conversationListPageURL({
    accountId: accountId.value,
    inboxId,
    label,
    teamId,
    conversationType: conversationTypeMap[name],
    customViewId,
  });
});

const isHMACVerified = computed(() => {
  if (!isAWebWidgetInbox.value) {
    return true;
  }
  return chatMetadata.value.hmac_verified;
});

const currentContact = computed(() =>
  store.getters['contacts/getContact'](props.chat.meta.sender.id)
);

const isSnoozed = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.SNOOZED
);

const snoozedDisplayText = computed(() => {
  const { snoozed_until: snoozedUntil } = currentChat.value;
  if (snoozedUntil) {
    return `${t('CONVERSATION.HEADER.SNOOZED_UNTIL')} ${snoozedReopenTime(snoozedUntil)}`;
  }
  return t('CONVERSATION.HEADER.SNOOZED_UNTIL_NEXT_REPLY');
});

const inbox = computed(() => {
  const { inbox_id: inboxId } = props.chat;
  return store.getters['inboxes/getInbox'](inboxId);
});

const hasMultipleInboxes = computed(
  () => store.getters['inboxes/getInboxes'].length > 1
);

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !currentContact.value?.blocked
);

const currentUser = useMapGetter('getCurrentUser');
const { takeOver, needsTakeOver } = useTakeOver();
const isTakingOver = ref(false);
const showTakeOver = computed(() => needsTakeOver(currentChat.value));
const onTakeOver = async () => {
  isTakingOver.value = true;
  await takeOver(currentChat.value);
  isTakingOver.value = false;
};

const queueNumber = computed(() => formatQueueNumber(props.chat.id));

// Who has the chat, in words: Tuntas AI while it is handling it, else the assigned agent, else nobody yet.
const assignmentText = computed(() => {
  const { status } = currentChat.value || {};
  if (status === wootConstants.STATUS_TYPE.PENDING) {
    return t('CHAT_LIST.CARD_STATUS.AI_HANDLING');
  }
  const assignee = chatMetadata.value?.assignee;
  if (!assignee) return t('CHAT_LIST.CARD_STATUS.UNASSIGNED');
  if (
    chatMetadata.value?.assignee_type !== 'AgentBot' &&
    assignee.id === currentUser.value?.id
  ) {
    return t('CHAT_LIST.CARD_STATUS.ASSIGNED_TO_YOU');
  }
  return t('CONVERSATION.HEADER.ASSIGNED_TO', { name: assignee.name });
});

const copyConversationId = async () => {
  try {
    await copyTextToClipboard(String(props.chat.id));
    useAlert(t('CONVERSATION.HEADER.COPY_ID_SUCCESS'));
  } catch (error) {
    // error
  }
};
</script>

<template>
  <!-- The header lays out by its own width (a container), not the window: with the contact panel open the pane is
       narrow even on a wide screen, and the actions then go under the name so who has the chat stays readable. -->
  <div
    ref="conversationHeader"
    class="conversation-header flex-1 w-full min-w-0"
  >
    <div
      class="conversation-header-layout flex flex-col gap-3 items-center justify-between w-full min-w-0 px-4 py-3"
    >
      <div
        class="conversation-header-identity flex items-center justify-start w-full max-w-full min-w-0"
      >
        <BackButton
          v-if="showBackButton"
          :back-url="backButtonUrl"
          class="me-2"
        />
        <Avatar
          :name="currentContact.name"
          :src="currentContact.thumbnail"
          :size="36"
          :status="currentContact.availability_status"
          hide-offline-status
        />
        <div class="flex flex-col items-start min-w-0 ms-3 overflow-hidden">
          <div class="flex flex-row items-center max-w-full gap-1 p-0 m-0">
            <span
              class="text-base font-semibold truncate leading-5 tracking-[-0.01em] text-n-slate-12"
            >
              {{ currentContact.name }}
            </span>
            <fluent-icon
              v-if="!isHMACVerified"
              v-tooltip="$t('CONVERSATION.UNVERIFIED_SESSION')"
              size="14"
              class="text-n-slate-10 my-0 mx-0 min-w-[14px] flex-shrink-0"
              icon="warning"
            />
          </div>

          <div
            class="flex items-center w-full min-w-0 gap-1.5 mt-1 overflow-hidden text-xs leading-4 conversation--header--actions text-n-slate-11 whitespace-nowrap"
          >
            <button
              v-tooltip="$t('CONVERSATION.HEADER.COPY_NUMBER')"
              type="button"
              class="flex-none font-mono font-medium tabular-nums text-n-slate-12 hover:text-n-blue-11 !p-0 cursor-pointer rounded focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand/40"
              @click="copyConversationId"
            >
              {{ queueNumber }}
            </button>
            <span v-if="hasMultipleInboxes" aria-hidden="true">·</span>
            <!-- The channel gives way first when the pane is narrow; who has the chat always stays readable. -->
            <InboxName
              v-if="hasMultipleInboxes"
              :inbox="inbox"
              class="!mx-0 min-w-0 shrink"
            />
            <span aria-hidden="true">·</span>
            <span class="flex-none">{{ assignmentText }}</span>
            <span v-if="isSnoozed">•</span>
            <span v-if="isSnoozed" class="font-medium text-n-slate-12 truncate">
              {{ snoozedDisplayText }}
            </span>
          </div>
        </div>
      </div>
      <div
        class="conversation-header-actions flex flex-row items-center justify-end flex-shrink-0 gap-2 w-full header-actions-wrap"
      >
        <SLACardLabel
          v-if="hasSlaPolicyId"
          :chat="chat"
          show-extended-info
          :parent-width="width"
          class="hidden md:flex"
        />
        <ConversationCallButton :inbox="inbox" :chat="currentChat" />
        <MoreActions :conversation-id="currentChat.id" />
        <NextButton
          v-if="showTakeOver"
          v-tooltip.bottom="$t('CONVERSATION.TAKE_OVER.HINT')"
          size="sm"
          icon="i-lucide-hand"
          :label="$t('CONVERSATION.TAKE_OVER.ACTION')"
          :is-loading="isTakingOver"
          @click="onTakeOver"
        />
      </div>
    </div>
  </div>
</template>

<style scoped>
.conversation-header {
  container-type: inline-size;
}

@container (min-width: 40rem) {
  .conversation-header-layout {
    flex-direction: row;
    min-height: 4rem;
  }

  .conversation-header-identity {
    flex: 1 1 0%;
    width: auto;
  }

  .conversation-header-actions {
    justify-content: flex-end;
    width: auto;
  }
}
</style>
