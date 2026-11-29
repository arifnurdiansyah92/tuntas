<script setup>
// Shown above the thread of a chat Tuntas AI handed to the team, until a human replies: when it was handed off and the
// reason the assistant gave (the private note its handoff tool writes).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { messageStamp } from 'shared/helpers/timeHelper';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const { t } = useI18n();
const currentChat = useMapGetter('getSelectedChat');

const handoffNote = computed(() => {
  const chat = currentChat.value;
  if (!chat?.id || chat.status !== 'open' || chat.first_reply_created_at) {
    return null;
  }
  const notes = (chat.messages || []).filter(
    message =>
      message.private &&
      message.sender_type === 'Captain::Assistant' &&
      message.content
  );
  return notes[notes.length - 1] || null;
});

const assistantName = computed(
  () => handoffNote.value?.sender?.name || t('CONVERSATION.HANDOFF_CARD.AI')
);
const handedOffAt = computed(() =>
  handoffNote.value ? messageStamp(handoffNote.value.created_at, 'h:mm a') : ''
);
</script>

<template>
  <section
    v-if="handoffNote"
    class="flex-none mx-4 mt-3 mb-2 px-4 py-3 border rounded-xl border-n-strong bg-n-solid-1 shadow-sm"
    :aria-label="t('CONVERSATION.HANDOFF_CARD.TITLE')"
  >
    <div class="flex items-center gap-2">
      <Icon icon="i-lucide-sparkles" class="size-4 text-n-blue-11 flex-none" />
      <h3 class="text-sm font-semibold leading-5 text-n-slate-12">
        {{ t('CONVERSATION.HANDOFF_CARD.TITLE') }}
      </h3>
      <span class="ms-auto text-xs text-n-slate-11 tabular-nums">
        {{
          t('CONVERSATION.HANDOFF_CARD.BY_AT', {
            name: assistantName,
            time: handedOffAt,
          })
        }}
      </span>
    </div>
    <dl
      class="grid grid-cols-[max-content_1fr] gap-x-4 gap-y-1 mt-2 text-[0.8125rem] leading-5"
    >
      <dt class="text-xs leading-5 text-n-slate-11">
        {{ t('CONVERSATION.HANDOFF_CARD.REASON') }}
      </dt>
      <dd class="text-n-slate-12 line-clamp-3 [text-wrap:pretty]">
        {{ handoffNote.content }}
      </dd>
    </dl>
  </section>
</template>
