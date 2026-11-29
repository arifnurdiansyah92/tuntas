<script setup>
// Where the customer's details in this chat came from, so the agent knows how much to trust them: the website passed a
// signed-in customer (verified with the identity hash, or not), or the visitor typed them in the pre-chat form.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const props = defineProps({
  // conversation.meta.identity_source: website_verified | website_unverified | pre_chat_form
  source: { type: String, default: '' },
});

const { t } = useI18n();

const SOURCES = {
  website_verified: {
    icon: 'i-lucide-shield-check',
    iconClass: 'text-n-teal-11',
    key: 'WEBSITE_VERIFIED',
  },
  website_unverified: {
    icon: 'i-lucide-shield-alert',
    iconClass: 'text-n-amber-11',
    key: 'WEBSITE_UNVERIFIED',
  },
  pre_chat_form: {
    icon: 'i-lucide-clipboard-list',
    iconClass: 'text-n-slate-11',
    key: 'PRE_CHAT_FORM',
  },
};

const detail = computed(() => SOURCES[props.source] || null);
</script>

<template>
  <p
    v-if="detail"
    class="flex items-start gap-2 px-2.5 py-2 mx-4 -mt-1 mb-3 rounded-lg bg-n-slate-3 text-xs leading-4 text-n-slate-11"
  >
    <Icon
      :icon="detail.icon"
      class="size-3.5 flex-none"
      :class="detail.iconClass"
    />
    <span>{{ t(`CONVERSATION.IDENTITY_SOURCE.${detail.key}`) }}</span>
  </p>
</template>
