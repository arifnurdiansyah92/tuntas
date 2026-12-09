<script setup>
import { reactive, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useVuelidate } from '@vuelidate/core';
import { required } from '@vuelidate/validators';
import { useAlert } from 'dashboard/composables';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useBranding } from 'shared/composables/useBranding';
import { isPhoneE164 } from 'shared/helpers/Validators';

import Banner from 'dashboard/components-next/banner/Banner.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();
const store = useStore();
const router = useRouter();
const { replaceInstallationName } = useBranding();

const uiFlags = useMapGetter('inboxes/getUIFlags');

const state = reactive({
  inboxName: '',
  phoneNumber: '',
});

const v$ = useVuelidate(
  {
    inboxName: { required },
    phoneNumber: { required, isPhoneE164 },
  },
  state
);

const formErrors = computed(() => ({
  inboxName: v$.value.inboxName.$error
    ? t('INBOX_MGMT.ADD.WHATSAPP.INBOX_NAME.ERROR')
    : '',
  phoneNumber: v$.value.phoneNumber.$error
    ? t('INBOX_MGMT.ADD.WHATSAPP.PHONE_NUMBER.ERROR')
    : '',
}));

const rules = computed(() => [
  t('INBOX_MGMT.ADD.WHATSAPP_WEB.RULES.UNOFFICIAL'),
  replaceInstallationName(t('INBOX_MGMT.ADD.WHATSAPP_WEB.RULES.WINDOW')),
  t('INBOX_MGMT.ADD.WHATSAPP_WEB.RULES.SAME_NUMBER'),
]);

const createChannel = async () => {
  const isFormValid = await v$.value.$validate();
  if (!isFormValid) return;

  try {
    const whatsappChannel = await store.dispatch('inboxes/createChannel', {
      name: state.inboxName.trim(),
      channel: {
        type: 'whatsapp',
        phone_number: state.phoneNumber,
        provider: 'whatsapp_web',
        provider_config: {},
      },
    });

    router.replace({
      name: 'settings_inboxes_add_agents',
      params: { page: 'new', inbox_id: whatsappChannel.id },
    });
  } catch (error) {
    useAlert(error.message || t('INBOX_MGMT.ADD.WHATSAPP.API.ERROR_MESSAGE'));
  }
};
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-col gap-2 items-start text-start">
      <div
        class="flex justify-center items-center mb-4 rounded-full size-11 bg-n-alpha-2"
      >
        <Icon icon="i-lucide-qr-code" class="size-6 text-n-slate-10" />
      </div>
      <h3 class="text-base font-medium text-n-slate-12">
        {{ t('INBOX_MGMT.ADD.WHATSAPP_WEB.TITLE') }}
      </h3>
      <p class="mb-0 text-sm text-n-slate-11">
        {{ replaceInstallationName(t('INBOX_MGMT.ADD.WHATSAPP_WEB.DESC')) }}
      </p>
    </div>

    <Banner color="amber">
      <div class="flex gap-3 items-start text-start">
        <Icon
          icon="i-lucide-triangle-alert"
          class="flex-shrink-0 size-4 mt-0.5"
        />
        <div class="flex flex-col gap-1">
          <span class="font-medium">
            {{ t('INBOX_MGMT.ADD.WHATSAPP_WEB.RULES.TITLE') }}
          </span>
          <ul class="space-y-1 ps-4">
            <li v-for="rule in rules" :key="rule">{{ rule }}</li>
          </ul>
        </div>
      </div>
    </Banner>

    <form class="flex flex-col gap-4" @submit.prevent="createChannel">
      <Input
        v-model="state.inboxName"
        :label="t('INBOX_MGMT.ADD.WHATSAPP.INBOX_NAME.LABEL')"
        :placeholder="t('INBOX_MGMT.ADD.WHATSAPP.INBOX_NAME.PLACEHOLDER')"
        :message="formErrors.inboxName"
        :message-type="formErrors.inboxName ? 'error' : 'info'"
        @blur="v$.inboxName.$touch"
      />
      <Input
        v-model="state.phoneNumber"
        type="tel"
        :label="t('INBOX_MGMT.ADD.WHATSAPP.PHONE_NUMBER.LABEL')"
        :placeholder="t('INBOX_MGMT.ADD.WHATSAPP_WEB.PHONE_PLACEHOLDER')"
        :message="formErrors.phoneNumber"
        :message-type="formErrors.phoneNumber ? 'error' : 'info'"
        @blur="v$.phoneNumber.$touch"
      />
      <div>
        <NextButton
          type="submit"
          :label="t('INBOX_MGMT.ADD.WHATSAPP.SUBMIT_BUTTON')"
          :is-loading="uiFlags.isCreating"
        />
      </div>
    </form>
  </div>
</template>
