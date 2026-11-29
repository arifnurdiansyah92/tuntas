<script>
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';

// The bubble takes the widget color and its readable text color from the CSS variables App.vue sets.
export default {
  name: 'UserMessageBubble',
  props: {
    message: {
      type: String,
      default: '',
    },
  },
  setup() {
    const { formatMessage } = useMessageFormatter();
    return {
      formatMessage,
    };
  },
};
</script>

<template>
  <div
    v-dompurify-html="formatMessage(message, false)"
    class="chat-bubble user"
  />
</template>

<style lang="scss" scoped>
.chat-bubble.user {
  :deep(p code) {
    @apply bg-[var(--widget-hover)] text-[color:var(--widget-text)];
  }

  :deep(pre) {
    @apply text-[color:var(--widget-text)] bg-[var(--widget-hover)];

    code {
      @apply bg-transparent text-[color:var(--widget-text)];
    }
  }

  :deep(blockquote) {
    @apply bg-transparent border-[color:var(--widget-hover)] ltr:border-l-2 rtl:border-r-2 border-solid;

    p {
      @apply text-[color:var(--widget-text)] opacity-90;
    }
  }
}
</style>
