<script setup>
import { IFrameHelper } from 'widget/helpers/utils';
import { TUNTAS_ON_START_CONVERSATION } from '../constants/sdkEvents';
import AvailabilityContainer from 'widget/components/Availability/AvailabilityContainer.vue';
import WidgetButton from 'widget/components/WidgetButton.vue';

const props = defineProps({
  availableAgents: { type: Array, default: () => [] },
  hasConversation: { type: Boolean, default: false },
});

const emit = defineEmits(['startConversation']);

const startConversation = () => {
  emit('startConversation');
  if (!props.hasConversation) {
    IFrameHelper.sendMessage({
      event: 'onEvent',
      eventIdentifier: TUNTAS_ON_START_CONVERSATION,
      data: { hasConversation: false },
    });
  }
};
</script>

<template>
  <div
    class="flex flex-col w-full gap-4 p-4 border border-solid shadow-sm rounded-xl border-n-strong bg-n-solid-1"
  >
    <AvailabilityContainer :agents="availableAgents" show-header show-avatars />

    <WidgetButton block @click="startConversation">
      {{
        hasConversation
          ? $t('CONTINUE_CONVERSATION')
          : $t('START_CONVERSATION')
      }}
    </WidgetButton>
  </div>
</template>
