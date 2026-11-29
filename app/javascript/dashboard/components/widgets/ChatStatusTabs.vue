<script setup>
// Status tabs above the conversation list: open chats, chats Tuntas AI is handling, snoozed and resolved, with counts
// for the first two so the agent sees at a glance how many chats are waiting and how many the AI holds.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import wootConstants from 'dashboard/constants/globals';

const props = defineProps({
  activeStatus: { type: String, default: wootConstants.STATUS_TYPE.OPEN },
  // { open: Number, pending: Number }; a missing count hides its number
  counts: { type: Object, default: () => ({}) },
});

const emit = defineEmits(['changeFilter']);

const { t } = useI18n();
const store = useStore();
const { updateUISettings } = useUISettings();
const chatSortFilter = useMapGetter('getChatSortFilter');

const STATUSES = ['open', 'pending', 'snoozed', 'resolved'];
const tabs = computed(() =>
  STATUSES.map(status => ({
    status,
    label: t(`CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.${status}.TEXT`),
    count: props.counts[status],
  }))
);

const tabRefs = ref([]);

const selectStatus = status => {
  if (status === props.activeStatus) return;
  emit('changeFilter', status, 'status');
  store.dispatch('setChatStatusFilter', status);
  updateUISettings({
    conversations_filter_by: {
      status,
      order_by:
        chatSortFilter.value ||
        wootConstants.SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC,
    },
  });
};

// Arrow keys move between tabs, as in any tab list.
const onKeydown = (event, index) => {
  const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key];
  if (!step) return;
  event.preventDefault();
  const direction = document.dir === 'rtl' ? -step : step;
  const next = (index + direction + STATUSES.length) % STATUSES.length;
  tabRefs.value[next]?.focus();
  selectStatus(STATUSES[next]);
};

const formatCount = count => (count > 99 ? '99+' : String(count));
</script>

<template>
  <div
    role="tablist"
    :aria-label="t('CHAT_LIST.STATUS_TABS_LABEL')"
    class="flex h-9 p-[3px] mx-3 rounded-lg bg-n-slate-3"
  >
    <button
      v-for="(tab, index) in tabs"
      :key="tab.status"
      :ref="element => (tabRefs[index] = element)"
      type="button"
      role="tab"
      :aria-selected="tab.status === activeStatus"
      :tabindex="
        tab.status === activeStatus ||
        (!STATUSES.includes(activeStatus) && index === 0)
          ? 0
          : -1
      "
      class="inline-flex items-center justify-center flex-auto min-w-0 gap-1.5 px-2 rounded-md text-[0.8125rem] font-medium leading-5 transition-colors duration-150 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand/40"
      :class="
        tab.status === activeStatus
          ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
          : 'text-n-slate-11 hover:text-n-slate-12'
      "
      @click="selectStatus(tab.status)"
      @keydown="onKeydown($event, index)"
    >
      <span class="truncate">{{ tab.label }}</span>
      <span
        v-if="Number.isFinite(tab.count)"
        class="text-xs font-normal tabular-nums text-n-slate-11"
      >
        {{ formatCount(tab.count) }}
      </span>
    </button>
  </div>
</template>
