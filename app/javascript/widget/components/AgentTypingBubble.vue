<script>
export default {
  name: 'AgentTypingBubble',
  data() {
    return {
      dotDelays: [
        '[animation-delay:0ms]',
        '[animation-delay:150ms]',
        '[animation-delay:300ms]',
      ],
    };
  },
};
</script>

<template>
  <div class="agent-message-wrap sticky bottom-1">
    <div class="agent-message">
      <div class="avatar-wrap" />
      <div class="message-wrap mt-2">
        <div
          class="chat-bubble agent typing-bubble"
          role="status"
          :aria-label="$t('AGENT_TYPING')"
        >
          <span
            v-for="delay in dotDelays"
            :key="delay"
            class="rounded-full size-1.5 bg-n-slate-9 animate-bounce motion-reduce:animate-none"
            :class="delay"
          />
        </div>
      </div>
    </div>
  </div>
</template>

<style lang="scss" scoped>
.typing-bubble {
  @apply inline-flex items-center gap-1 px-3.5 py-3;
}
</style>
