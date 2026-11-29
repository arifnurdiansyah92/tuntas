<script setup>
// The widget's button, in the shadcn/ui shape: 36px, 8px radius. The primary variant carries the inbox's
// widget color with the readable text color App.vue derives for it.
defineProps({
  variant: {
    type: String,
    default: 'primary',
    validator: value => ['primary', 'outline', 'ghost'].includes(value),
  },
  type: { type: String, default: 'button' },
  block: { type: Boolean, default: false },
  loading: { type: Boolean, default: false },
  disabled: { type: Boolean, default: false },
});
</script>

<template>
  <button
    :type="type"
    :disabled="disabled || loading"
    :aria-busy="loading || undefined"
    class="inline-flex items-center justify-center gap-2 px-4 text-sm font-medium rounded-lg outline-none select-none h-9 whitespace-nowrap transition-[opacity,background-color,box-shadow] duration-150 focus-visible:ring-[3px] focus-visible:ring-[color:var(--widget-ring)] disabled:cursor-not-allowed disabled:opacity-50"
    :class="{
      'w-full': block,
      'bg-[var(--widget-color)] text-[color:var(--widget-text)] shadow-sm hover:opacity-90':
        variant === 'primary',
      'border border-solid border-n-strong bg-n-solid-1 text-n-slate-12 shadow-sm hover:bg-n-slate-3':
        variant === 'outline',
      'bg-transparent text-n-slate-11 hover:bg-n-slate-3 hover:text-n-slate-12':
        variant === 'ghost',
    }"
  >
    <span
      v-if="loading"
      class="i-lucide-loader-circle size-4 animate-spin"
      aria-hidden="true"
    />
    <slot />
  </button>
</template>
