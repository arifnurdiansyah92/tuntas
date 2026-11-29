<script setup>
import HeaderActions from './HeaderActions.vue';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';

defineProps({
  avatarUrl: {
    type: String,
    default: '',
  },
  introHeading: {
    type: String,
    default: '',
  },
  introBody: {
    type: String,
    default: '',
  },
  showPopoutButton: {
    type: Boolean,
    default: false,
  },
});

const { formatMessage } = useMessageFormatter();
</script>

<template>
  <header
    class="relative w-full px-5 pt-6 pb-6 shrink-0 bg-[var(--widget-color)] text-[color:var(--widget-text)]"
  >
    <HeaderActions
      class="absolute top-3 ltr:right-3 rtl:left-3"
      :show-popout-button="showPopoutButton"
      :show-end-conversation-button="false"
    />
    <img
      v-if="avatarUrl"
      class="object-cover mb-4 rounded-full size-10 ring-2 ring-white/40"
      :src="avatarUrl"
      alt=""
    />
    <h2
      v-dompurify-html="introHeading"
      class="text-xl font-semibold leading-7 tracking-tight ltr:pr-10 rtl:pl-10 line-clamp-3"
    />
    <div
      v-dompurify-html="formatMessage(introBody)"
      class="mt-1 text-sm leading-5 opacity-90 [&_a]:underline line-clamp-4"
    />
  </header>
</template>
