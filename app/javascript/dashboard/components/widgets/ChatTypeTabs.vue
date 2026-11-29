<script setup>
// Assignee filter of the conversation list (mine, unassigned, all), as a row of small toggle buttons with counts.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import wootConstants from 'dashboard/constants/globals';

const props = defineProps({
  items: {
    type: Array,
    default: () => [],
  },
  activeTab: {
    type: String,
    default: wootConstants.ASSIGNEE_TYPE.ME,
  },
});

const emit = defineEmits(['chatTabChange']);

const { t } = useI18n();

const activeTabIndex = computed(() => {
  return props.items.findIndex(item => item.key === props.activeTab);
});

const onTabChange = selectedTabIndex => {
  if (selectedTabIndex >= 0 && selectedTabIndex < props.items.length) {
    const selectedItem = props.items[selectedTabIndex];
    if (selectedItem.key !== props.activeTab) {
      emit('chatTabChange', selectedItem.key);
    }
  }
};

const keyboardEvents = {
  'Alt+KeyN': {
    action: () => {
      if (props.activeTab === wootConstants.ASSIGNEE_TYPE.ALL) {
        onTabChange(0);
      } else {
        const nextIndex = (activeTabIndex.value + 1) % props.items.length;
        onTabChange(nextIndex);
      }
    },
  },
};

useKeyboardEvents(keyboardEvents);

const formatCount = count => (count > 999 ? '999+' : String(count));
</script>

<template>
  <div
    role="group"
    :aria-label="t('CHAT_LIST.ASSIGNEE_FILTER_LABEL')"
    class="flex flex-wrap items-center gap-2 px-3 pt-2.5 pb-3 border-b border-n-weak"
  >
    <button
      v-for="(item, index) in items"
      :key="item.key"
      type="button"
      :aria-pressed="item.key === activeTab"
      class="inline-flex items-center h-8 gap-1.5 px-3 rounded-lg border text-[0.8125rem] font-medium leading-5 transition-colors duration-150 focus-visible:outline-none focus-visible:ring-[3px] focus-visible:ring-n-brand/30"
      :class="
        item.key === activeTab
          ? 'bg-n-slate-3 border-transparent text-n-slate-12'
          : 'bg-n-solid-1 border-n-strong text-n-slate-11 shadow-sm hover:bg-n-slate-2 hover:text-n-slate-12'
      "
      @click="onTabChange(index)"
    >
      {{ item.name }}
      <span class="text-xs font-normal tabular-nums text-n-slate-11">
        {{ formatCount(item.count) }}
      </span>
    </button>
  </div>
</template>
