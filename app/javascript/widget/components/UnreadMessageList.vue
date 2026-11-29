<script>
import { mapGetters } from 'vuex';
import configMixin from '../mixins/configMixin';
import { ON_UNREAD_MESSAGE_CLICK } from '../constants/widgetBusEvents';
import UnreadMessage from 'widget/components/UnreadMessage.vue';
import { emitter } from 'shared/helpers/mitt';

export default {
  name: 'Unread',
  components: {
    UnreadMessage,
  },
  mixins: [configMixin],
  props: {
    messages: {
      type: Array,
      required: true,
    },
  },
  emits: ['close'],
  computed: {
    ...mapGetters({
      unreadMessageCount: 'conversation/getUnreadMessageCount',
    }),
    sender() {
      const [firstMessage] = this.messages;
      return firstMessage.sender || {};
    },
  },
  methods: {
    openConversationView() {
      emitter.emit(ON_UNREAD_MESSAGE_CLICK);
    },
    closeFullView() {
      this.$emit('close');
    },
    getMessageContent(message) {
      const { attachments, content } = message;
      const hasAttachments = attachments && attachments.length;

      if (content) return content;

      if (hasAttachments) {
        const key = `ATTACHMENTS.${attachments[0].file_type}.CONTENT`;
        return this.$te(key) ? this.$t(key) : this.$t('ATTACHMENTS.file.CONTENT');
      }

      return '';
    },
  },
};
</script>

<template>
  <div class="unread-wrap" dir="ltr">
    <div class="close-unread-wrap">
      <button class="close-unread-button" @click="closeFullView">
        <span class="i-lucide-x size-3.5" aria-hidden="true" />
        {{ $t('UNREAD_VIEW.CLOSE_MESSAGES_BUTTON') }}
      </button>
    </div>
    <div class="unread-messages">
      <UnreadMessage
        v-for="(message, index) in messages"
        :key="message.id"
        :message-type="message.messageType"
        :message-id="message.id"
        :show-sender="!index"
        :sender="message.sender"
        :message="getMessageContent(message)"
        :campaign-id="message.campaignId"
      />
    </div>

    <div class="open-read-view-wrap">
      <button
        v-if="unreadMessageCount"
        class="open-messages-button"
        @click="openConversationView"
      >
        {{ $t('UNREAD_VIEW.VIEW_MESSAGES_BUTTON') }}
        <span class="i-lucide-arrow-right size-4 rtl:rotate-180" aria-hidden="true" />
      </button>
    </div>
  </div>
</template>

<style lang="scss" scoped>
.unread-wrap {
  width: 100%;
  height: auto;
  max-height: 100vh;
  background: transparent;
  display: flex;
  flex-direction: column;
  flex-wrap: nowrap;
  justify-content: flex-end;
  overflow: hidden;

  .unread-messages {
    @apply pb-2;
  }

  .open-messages-button {
    @apply inline-flex items-center gap-1.5 h-8 px-3 mb-1 rounded-lg border border-solid border-n-strong bg-n-solid-1 text-sm font-medium text-n-slate-12 shadow-sm outline-none transition-colors hover:bg-n-slate-3 focus-visible:ring-[3px] focus-visible:ring-[color:var(--widget-ring)];
  }

  .close-unread-button {
    @apply inline-flex items-center gap-1 h-7 px-2.5 mb-3 rounded-lg border border-solid border-n-strong bg-n-solid-1 text-xs font-medium text-n-slate-11 shadow-sm outline-none transition-colors hover:bg-n-slate-3 hover:text-n-slate-12 focus-visible:ring-[3px] focus-visible:ring-[color:var(--widget-ring)];
  }
}
</style>
