<script>
export default {
  name: 'MessageReplyButton',
};
</script>

<template>
  <button
    class="inline-flex items-center justify-center mb-1 rounded-md outline-none size-6 text-n-slate-11 hover:bg-n-slate-3 hover:text-n-slate-12 focus-visible:opacity-100 focus-visible:ring-[3px] focus-visible:ring-[color:var(--widget-ring)]"
    :aria-label="$t('REPLY_TO_MESSAGE')"
    :title="$t('REPLY_TO_MESSAGE')"
  >
    <span class="i-lucide-reply size-3.5 rtl:-scale-x-100" aria-hidden="true" />
  </button>
</template>
