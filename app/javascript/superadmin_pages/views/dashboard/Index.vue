<script setup>
import { computed, onMounted, ref } from 'vue';
import parseISO from 'date-fns/parseISO';
import BarChart from 'shared/components/charts/BarChart.vue';

// Labels come translated from the page (super_admin/dashboard/index.html.erb, config/locales).
const props = defineProps({
  componentData: {
    type: Object,
    default: () => ({}),
  },
});

const labels = computed(() => props.componentData.labels || {});
const stats = ref(null);
const failed = ref(false);

const loading = computed(() => !stats.value && !failed.value);

onMounted(async () => {
  try {
    const response = await fetch(window.location.pathname, {
      headers: { Accept: 'application/json' },
    });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    stats.value = await response.json();
  } catch {
    failed.value = true;
  }
});

const metrics = computed(() => [
  {
    key: 'accounts',
    icon: 'i-lucide-building-2',
    label: labels.value.accounts,
    value: stats.value?.accountsCount,
  },
  {
    key: 'users',
    icon: 'i-lucide-users',
    label: labels.value.users,
    value: stats.value?.usersCount,
  },
  {
    key: 'inboxes',
    icon: 'i-lucide-inbox',
    label: labels.value.inboxes,
    value: stats.value?.inboxesCount,
  },
  {
    key: 'conversations',
    icon: 'i-lucide-message-square',
    label: labels.value.conversations,
    value: stats.value?.conversationsCount,
  },
]);

const dayLabel = day =>
  parseISO(day).toLocaleDateString(props.componentData.locale, {
    day: '2-digit',
    month: 'short',
  });

const chartData = computed(() => {
  const sourceData = stats.value?.chartData || [];
  return {
    categories: sourceData.map(([day]) => dayLabel(day)),
    series: [
      {
        id: 'conversations',
        label: labels.value.conversations,
        color: 'rgb(var(--brand))',
        data: sourceData.map(([, value]) => value),
      },
    ],
  };
});
</script>

<template>
  <div class="space-y-6">
    <div class="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
      <div v-for="item in metrics" :key="item.key" class="sa-card px-5 py-4">
        <div class="flex items-center justify-between gap-2">
          <p class="text-sm font-medium text-n-slate-11">{{ item.label }}</p>
          <span
            :class="item.icon"
            class="size-4 shrink-0 text-n-slate-10"
            aria-hidden="true"
          />
        </div>
        <p
          class="mt-2 h-8 text-2xl font-semibold leading-8 tabular-nums text-n-slate-12"
        >
          <span
            v-if="loading"
            class="inline-block h-7 w-16 animate-pulse rounded-md bg-n-slate-3 align-middle"
          />
          <template v-else>{{ item.value ?? labels.unavailable }}</template>
        </p>
      </div>
    </div>

    <section class="sa-card" aria-labelledby="conversations-chart-title">
      <div class="px-6 pt-5">
        <h2 id="conversations-chart-title" class="sa-card-title">
          {{ labels.chartTitle }}
        </h2>
        <p class="sa-card-description">{{ labels.chartDescription }}</p>
      </div>
      <div
        v-if="loading"
        class="mx-6 mb-6 mt-4 h-72 animate-pulse rounded-lg bg-n-slate-2"
      />
      <p
        v-else-if="failed"
        class="flex items-center gap-2 px-6 pb-8 pt-6 text-sm text-n-slate-11"
      >
        <span
          class="i-lucide-circle-alert size-4 shrink-0 text-n-ruby-11"
          aria-hidden="true"
        />
        {{ labels.error }}
      </p>
      <div v-else class="min-w-0 px-4 pb-4 pt-2">
        <BarChart
          :data="chartData"
          :height="320"
          timeseries
          :aria-label="labels.chartAria"
        />
      </div>
    </section>
  </div>
</template>
