<script setup>
import { toRef } from 'vue';
import { useRouter } from 'vue-router';
import HeaderActions from './HeaderActions.vue';
import AvailabilityContainer from 'widget/components/Availability/AvailabilityContainer.vue';
import { useAvailability } from 'widget/composables/useAvailability';

const props = defineProps({
  avatarUrl: { type: String, default: '' },
  title: { type: String, default: '' },
  showPopoutButton: { type: Boolean, default: false },
  showBackButton: { type: Boolean, default: false },
  availableAgents: { type: Array, default: () => [] },
});

const availableAgents = toRef(props, 'availableAgents');

const router = useRouter();
const { isOnline } = useAvailability(availableAgents);

const onBackButtonClick = () => {
  router.replace({ name: 'home' });
};
</script>

<template>
  <header
    class="flex items-center justify-between w-full gap-2 px-3 py-3 shrink-0 bg-[var(--widget-color)] text-[color:var(--widget-text)]"
  >
    <div class="flex items-center min-w-0 gap-2.5">
      <button
        v-if="showBackButton"
        class="widget-header-button"
        :aria-label="$t('HEADER.BACK')"
        :title="$t('HEADER.BACK')"
        @click="onBackButtonClick"
      >
        <span class="i-lucide-chevron-left size-5 rtl:rotate-180" />
      </button>
      <img
        v-if="avatarUrl"
        class="object-cover rounded-full size-8 shrink-0"
        :class="{ 'ltr:ml-1.5 rtl:mr-1.5': !showBackButton }"
        :src="avatarUrl"
        alt=""
      />
      <div
        class="flex flex-col min-w-0"
        :class="{ 'ltr:pl-1.5 rtl:pr-1.5': !showBackButton && !avatarUrl }"
      >
        <div class="flex items-center gap-1.5 text-sm font-semibold leading-5">
          <span v-dompurify-html="title" class="truncate" />
          <span
            v-if="isOnline"
            class="rounded-full size-2 shrink-0 bg-n-teal-9 ring-2 ring-white/80"
            aria-hidden="true"
          />
        </div>
        <AvailabilityContainer
          :agents="availableAgents"
          :show-header="false"
          :show-avatars="false"
          text-classes="text-xs leading-4 opacity-90 truncate"
        />
      </div>
    </div>
    <HeaderActions :show-popout-button="showPopoutButton" />
  </header>
</template>
