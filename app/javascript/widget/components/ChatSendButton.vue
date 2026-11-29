<script setup>
defineProps({
  loading: {
    type: Boolean,
    default: false,
  },
  disabled: {
    type: Boolean,
    default: false,
  },
});
</script>

<template>
  <button
    type="submit"
    :disabled="disabled || loading"
    :aria-label="$t('SEND_MESSAGE')"
    :title="$t('SEND_MESSAGE')"
    class="inline-flex items-center justify-center rounded-md shadow-sm outline-none size-8 shrink-0 ltr:ml-0.5 rtl:mr-0.5 bg-[var(--widget-color)] text-[color:var(--widget-text)] transition-opacity duration-150 hover:opacity-90 focus-visible:ring-[3px] focus-visible:ring-[color:var(--widget-ring)] disabled:opacity-50"
  >
    <span
      class="size-4"
      :class="
        loading
          ? 'i-lucide-loader-circle animate-spin'
          : 'i-lucide-send-horizontal rtl:-scale-x-100'
      "
      aria-hidden="true"
    />
  </button>
</template>
