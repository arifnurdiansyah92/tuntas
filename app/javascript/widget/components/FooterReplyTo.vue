<script>
export default {
  name: 'FooterReplyTo',
  props: {
    inReplyTo: {
      type: Object,
      default: () => {},
    },
  },
  emits: ['dismiss'],
  computed: {
    replyToAttachment() {
      if (!this.inReplyTo?.attachments?.length) {
        return '';
      }

      const [{ file_type: fileType } = {}] = this.inReplyTo.attachments;
      return this.$t(`ATTACHMENTS.${fileType}.CONTENT`);
    },
  },
};
</script>

<template>
  <div
    class="flex items-center gap-2 py-1.5 mb-2 border border-solid rounded-lg ltr:pl-3 rtl:pr-3 ltr:pr-1 rtl:pl-1 border-n-strong bg-n-solid-1 text-[13px] text-n-slate-11"
  >
    <div class="items-center flex-grow truncate">
      <span class="font-medium text-n-slate-12">
        {{ $t('FOOTER_REPLY_TO.REPLY_TO') }}
      </span>
      {{ inReplyTo.content || replyToAttachment }}
    </div>
    <button
      class="widget-icon-button !size-7"
      :aria-label="$t('FOOTER_REPLY_TO.CANCEL')"
      :title="$t('FOOTER_REPLY_TO.CANCEL')"
      @click="$emit('dismiss')"
    >
      <span class="i-lucide-x size-4" aria-hidden="true" />
    </button>
  </div>
</template>
