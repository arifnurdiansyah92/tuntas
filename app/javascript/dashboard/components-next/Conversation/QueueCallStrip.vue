<script setup>
// The call strip (Antrean Loket): while a chat that needs a human is waiting, its queue number shows on a counter
// display with who is waiting, why and for how long, until an agent opens it. Inline at the top of the conversation
// pane; floating in a corner on pages that have no conversation pane.
import { computed, onBeforeUnmount, onMounted } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useMapGetter } from 'dashboard/composables/store';
import {
  useQueueCalls,
  useQueueCallStripSlot,
  formatQueueNumber,
  formatWait,
  isHandedOffByAI,
  waitingSeconds,
} from 'dashboard/composables/useQueueCalls';
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  floating: { type: Boolean, default: false },
});

const { t } = useI18n();
const router = useRouter();
const store = useStore();
const accountId = useMapGetter('getCurrentAccountId');
const { calls, isMuted, muteCall, markOpened, soundBlocked, nowMs } =
  useQueueCalls();
const { inlineStripCount, registerInlineStrip } = useQueueCallStripSlot();

let unregister = null;
onMounted(() => {
  if (!props.floating) unregister = registerInlineStrip();
});
onBeforeUnmount(() => unregister?.());

const call = computed(() => calls.value[0]);
const othersCount = computed(() => Math.max(0, calls.value.length - 1));
const isVisible = computed(
  () => !!call.value && (!props.floating || inlineStripCount.value === 0)
);

const inbox = computed(() =>
  call.value ? store.getters['inboxes/getInbox'](call.value.inbox_id) : {}
);
const contactName = computed(() => call.value?.meta?.sender?.name || '');
const queueNumber = computed(() => formatQueueNumber(call.value?.id));
const reason = computed(() =>
  isHandedOffByAI(call.value)
    ? t('CONVERSATION.QUEUE_CALL.HANDED_OFF')
    : t('CONVERSATION.QUEUE_CALL.NEW_CHAT')
);
const waitText = computed(() =>
  t('CONVERSATION.QUEUE_CALL.WAITING', {
    time: formatWait(waitingSeconds(call.value, nowMs.value)),
  })
);

const openCall = () => {
  const conversation = call.value;
  if (!conversation) return;
  markOpened(conversation);
  router.push(
    frontendURL(
      conversationUrl({ accountId: accountId.value, id: conversation.id })
    )
  );
};
const silence = () => call.value && muteCall(call.value);
</script>

<template>
  <Transition
    enter-active-class="transition duration-200 ease-out motion-reduce:transition-none"
    enter-from-class="-translate-y-2 opacity-0"
    leave-active-class="transition duration-150 ease-in motion-reduce:transition-none"
    leave-to-class="opacity-0"
  >
    <section
      v-if="isVisible"
      :key="call.id"
      role="status"
      aria-live="polite"
      :aria-label="
        t('CONVERSATION.QUEUE_CALL.ARIA', {
          number: queueNumber,
          name: contactName,
        })
      "
      class="flex items-center gap-3 bg-n-called-surface"
      :class="
        floating
          ? 'fixed bottom-4 max-md:bottom-20 z-50 w-[22rem] max-w-[calc(100vw-2rem)] p-3 ltr:right-4 rtl:left-4 rounded-xl border border-n-called-border shadow-lg flex-wrap'
          : 'queue-call-strip min-h-14 flex-none px-3 sm:px-4 py-2 border-b border-n-called-border'
      "
    >
      <span
        class="call-display flex-none px-2.5 py-1 rounded-lg bg-n-display text-n-called font-mono font-semibold tabular-nums whitespace-nowrap dark:ring-1 dark:ring-n-called-border"
        :class="
          floating
            ? 'text-2xl leading-7'
            : 'text-2xl leading-7 sm:text-[1.75rem] sm:leading-8'
        "
      >
        {{ queueNumber }}
      </span>
      <div class="min-w-0 flex-1">
        <!-- Who, which channel and why always show: in a narrow pane the lines wrap instead of being cut. -->
        <p
          class="text-[0.8125rem] leading-[1.125rem] font-semibold text-n-slate-12 break-words"
        >
          {{ contactName }}
          <span
            v-if="inbox.name"
            class="queue-call-channel font-normal text-n-slate-11 whitespace-nowrap"
          >
            · {{ inbox.name }}
          </span>
        </p>
        <p
          class="flex flex-wrap min-w-0 gap-x-1 text-xs leading-4 text-n-called-text"
        >
          <span class="font-medium tabular-nums whitespace-nowrap">
            {{ waitText }}
          </span>
          <span class="whitespace-nowrap">· {{ reason }}</span>
          <span v-if="othersCount" class="text-n-slate-11 whitespace-nowrap">
            · {{ t('CONVERSATION.QUEUE_CALL.MORE', { count: othersCount }) }}
          </span>
        </p>
      </div>
      <div
        class="flex items-center gap-2 flex-none"
        :class="{ 'w-full justify-end': floating }"
      >
        <!-- The click itself is the interaction the browser waits for; the ringer plays on it. -->
        <NextButton
          v-if="soundBlocked"
          size="sm"
          variant="outline"
          color="slate"
          icon="i-lucide-volume-2"
          :label="t('CONVERSATION.QUEUE_CALL.ENABLE_SOUND')"
          :title="t('CONVERSATION.QUEUE_CALL.SOUND_BLOCKED')"
        />
        <NextButton
          v-else-if="!isMuted(call)"
          size="sm"
          variant="ghost"
          color="slate"
          icon="i-lucide-bell-off"
          :label="t('CONVERSATION.QUEUE_CALL.MUTE')"
          :aria-label="t('CONVERSATION.QUEUE_CALL.MUTE')"
          class="queue-call-mute"
          @click="silence"
        />
        <NextButton
          size="sm"
          variant="outline"
          color="slate"
          :label="t('CONVERSATION.QUEUE_CALL.OPEN')"
          @click="openCall"
        />
      </div>
    </section>
  </Transition>
</template>

<style scoped>
/* The number blinks once per ring (the ringer repeats every 5 seconds). */
.call-display {
  animation: call-blink 5s ease-out infinite;
}

@keyframes call-blink {
  0%,
  12% {
    background-color: rgb(var(--display));
  }

  4% {
    background-color: rgb(var(--display) / 0.72);
  }
}

@media (prefers-reduced-motion: reduce) {
  .call-display {
    animation: none;
  }
}

/* The inline strip sizes its buttons to its own width (the pane narrows when the contact panel opens), not to the
   window: below about 34rem the mute button keeps only its icon. */
.queue-call-strip {
  container-type: inline-size;
}

@container (max-width: 34rem) {
  .queue-call-mute :deep(span.truncate) {
    display: none;
  }
}

/* Phone-narrow: the name, the wait and the reason stay; the calling chat's channel shows once it is opened. */
@container (max-width: 26rem) {
  .queue-call-channel {
    display: none;
  }

  .call-display {
    padding-inline: 0.375rem;
    font-size: 1.25rem;
    line-height: 1.75rem;
  }
}
</style>
