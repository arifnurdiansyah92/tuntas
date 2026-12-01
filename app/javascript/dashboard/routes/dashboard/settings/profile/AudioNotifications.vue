<script setup>
import { useAlert } from 'dashboard/composables';
import { useUISettings } from 'dashboard/composables/useUISettings';
import AudioAlertTone from './AudioAlertTone.vue';
import AudioAlertEvent from './AudioAlertEvent.vue';
import AudioAlertCondition from './AudioAlertCondition.vue';
import { computed, onMounted, ref, watch } from 'vue';
import { useStore } from 'dashboard/composables/store';
const store = useStore();
import { useI18n } from 'vue-i18n';
import camelcaseKeys from 'camelcase-keys';
import {
  initializeAudioAlerts,
  DEFAULT_AUDIO_ALERT_TYPE,
  DEFAULT_ALWAYS_PLAY_AUDIO_ALERT,
} from 'dashboard/helper/scriptHelpers';
import { useStoreGetters } from 'dashboard/composables/store';
import { CALL_SOUND_URL } from 'dashboard/composables/useQueueCalls';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const getters = useStoreGetters();
const currentUser = computed(() => getters.getCurrentUser.value);

const { uiSettings, updateUISettings } = useUISettings();

const { t } = useI18n();
const audioAlert = ref('');
const playAudioWhenTabIsInactive = ref(false);
const alertIfUnreadConversationExist = ref(false);
const alertTone = ref('ding');
const audioAlertConditions = ref([]);
const i18nKeyPrefix = 'PROFILE_SETTINGS.FORM.AUDIO_NOTIFICATIONS_SECTION';

const initializeNotificationUISettings = newUISettings => {
  const updatedUISettings = camelcaseKeys(newUISettings);

  audioAlert.value =
    updatedUISettings.enableAudioAlerts || DEFAULT_AUDIO_ALERT_TYPE;
  playAudioWhenTabIsInactive.value = !(
    updatedUISettings.alwaysPlayAudioAlert ?? DEFAULT_ALWAYS_PLAY_AUDIO_ALERT
  );
  alertIfUnreadConversationExist.value =
    updatedUISettings.alertIfUnreadAssignedConversationExist;
  audioAlertConditions.value = [
    {
      id: 'audio1',
      label: t(`${i18nKeyPrefix}.CONDITIONS.CONDITION_ONE`),
      model: playAudioWhenTabIsInactive.value,
      value: 'tab_is_inactive',
    },
    {
      id: 'audio2',
      label: t(`${i18nKeyPrefix}.CONDITIONS.CONDITION_TWO`),
      model: alertIfUnreadConversationExist.value,
      value: 'conversations_are_read',
    },
  ];
  alertTone.value = updatedUISettings.notificationTone || 'ding';
};

watch(
  uiSettings,
  value => {
    initializeNotificationUISettings(value);
  },
  { immediate: true }
);

const handleAudioConfigChange = value => {
  updateUISettings(value);
  initializeAudioAlerts(currentUser.value);
  useAlert(t('PROFILE_SETTINGS.FORM.API.UPDATE_SUCCESS'));
};

onMounted(() => {
  store.dispatch('userNotificationSettings/get');
});

const handAudioAlertChange = value => {
  audioAlert.value = value;
  handleAudioConfigChange({
    enable_audio_alerts: value,
  });
};
const handleAudioAlertConditions = (id, value) => {
  if (id === 'tab_is_inactive') {
    handleAudioConfigChange({
      always_play_audio_alert: !value,
    });
  } else if (id === 'conversations_are_read') {
    handleAudioConfigChange({
      alert_if_unread_assigned_conversation_exist: value,
    });
  }
};
const handleAudioToneChange = value => {
  handleAudioConfigChange({ notification_tone: value });
};

// The ring for chats waiting for an agent (new chats and Tuntas AI handoffs) is on unless the agent turns it off.
const queueRingEnabled = computed({
  get: () => uiSettings.value?.call_ring_enabled !== false,
  set: value => {
    updateUISettings({ call_ring_enabled: value });
    useAlert(t('PROFILE_SETTINGS.FORM.API.UPDATE_SUCCESS'));
  },
});
const playQueueRing = () => {
  new Audio(CALL_SOUND_URL).play().catch(() => {});
};
</script>

<template>
  <div id="profile-settings-notifications" class="flex flex-col gap-6">
    <section
      class="flex items-start justify-between gap-6 p-4 border rounded-xl border-n-strong bg-n-solid-1 shadow-sm"
    >
      <div class="min-w-0">
        <h3 id="queue-ring-title" class="text-sm font-medium text-n-slate-12">
          {{ $t(`${i18nKeyPrefix}.QUEUE_RING.TITLE`) }}
        </h3>
        <p class="mt-1 text-sm text-n-slate-11 max-w-prose">
          {{ $t(`${i18nKeyPrefix}.QUEUE_RING.DESCRIPTION`) }}
        </p>
        <NextButton
          class="mt-3"
          size="sm"
          variant="outline"
          color="slate"
          icon="i-lucide-volume-2"
          :label="$t(`${i18nKeyPrefix}.QUEUE_RING.TEST`)"
          @click="playQueueRing"
        />
      </div>
      <Switch v-model="queueRingEnabled" aria-labelledby="queue-ring-title" />
    </section>
    <AudioAlertTone
      :value="alertTone"
      :label="$t(`${i18nKeyPrefix}.DEFAULT_TONE.TITLE`)"
      @change="handleAudioToneChange"
    />

    <AudioAlertEvent
      :label="$t(`${i18nKeyPrefix}.ALERT_TYPE.TITLE`)"
      :value="audioAlert"
      @update="handAudioAlertChange"
    />

    <AudioAlertCondition
      :items="audioAlertConditions"
      :label="$t(`${i18nKeyPrefix}.CONDITIONS.TITLE`)"
      @change="handleAudioAlertConditions"
    />
  </div>
</template>
