<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import QRCode from 'qrcode';
import WhatsappWebSessionAPI from 'dashboard/api/inbox/whatsappWebSession';
import { useBranding } from 'shared/composables/useBranding';
import { formatPhoneNumber } from 'dashboard/components-next/taginput/helper/tagInputHelper';

import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

// The QR code changes every ~20 s while pairing, so poll fast until the session settles.
const POLL_INTERVAL_SETTLING = 2000;
const POLL_INTERVAL_IDLE = 15000;

const STATUS_DOT_CLASSES = {
  not_paired: 'bg-n-slate-9',
  pairing: 'bg-n-amber-9',
  connected: 'bg-n-teal-9',
  disconnected: 'bg-n-ruby-9',
};

const { t } = useI18n();
const { replaceInstallationName } = useBranding();

const session = ref(null);
const isUnavailable = ref(false);
const isSubmitting = ref(false);
const qrImage = ref('');
const disconnectDialogRef = ref(null);

const status = computed(() => session.value?.status);
const isSettling = computed(() =>
  ['pairing', 'connecting'].includes(status.value)
);

watch(
  () => session.value?.qr,
  async qr => {
    const dataUrl = qr ? await QRCode.toDataURL(qr, { width: 480 }) : '';
    // A newer code may have arrived while this one was being drawn
    if (qr === session.value?.qr) qrImage.value = dataUrl;
  }
);
const showQr = computed(() => status.value === 'pairing' && !!qrImage.value);
const showSpinner = computed(() => isSettling.value && !showQr.value);

const inboxPhone = computed(
  () => formatPhoneNumber(props.inbox.phone_number).formattedValue
);
const connectedPhone = computed(() =>
  session.value?.phone
    ? formatPhoneNumber(`+${session.value.phone}`).formattedValue
    : inboxPhone.value
);

const statusLabel = computed(() => {
  const labels = {
    not_paired: t('INBOX_MGMT.WHATSAPP_WEB.STATUS.NOT_PAIRED'),
    pairing: showQr.value
      ? t('INBOX_MGMT.WHATSAPP_WEB.STATUS.PAIRING')
      : t('INBOX_MGMT.WHATSAPP_WEB.PREPARING_QR'),
    connecting: t('INBOX_MGMT.WHATSAPP_WEB.STATUS.CONNECTING'),
    connected: t('INBOX_MGMT.WHATSAPP_WEB.STATUS.CONNECTED', {
      phone: connectedPhone.value,
    }),
    disconnected: t('INBOX_MGMT.WHATSAPP_WEB.STATUS.DISCONNECTED'),
  };
  return labels[status.value];
});

const notice = computed(() => {
  if (isUnavailable.value) {
    return t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.GATEWAY_UNAVAILABLE');
  }
  const messages = {
    qr_timeout: t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.QR_TIMEOUT'),
    phone_mismatch: t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.PHONE_MISMATCH', {
      phone: inboxPhone.value,
    }),
    logged_out: t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.LOGGED_OUT'),
    stream_replaced: t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.STREAM_REPLACED'),
    temporary_ban: t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.TEMPORARY_BAN'),
    client_outdated: replaceInstallationName(
      t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.CLIENT_OUTDATED')
    ),
    connect_failure: t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.CONNECT_FAILURE'),
    pairing_failed: t('INBOX_MGMT.WHATSAPP_WEB.ERRORS.PAIRING_FAILED'),
  };
  return messages[session.value?.error] || '';
});

const connectLabel = computed(() => {
  if (status.value === 'disconnected') {
    return t('INBOX_MGMT.WHATSAPP_WEB.BUTTONS.RECONNECT');
  }
  if (status.value === 'not_paired') {
    return session.value.error
      ? t('INBOX_MGMT.WHATSAPP_WEB.BUTTONS.NEW_QR')
      : t('INBOX_MGMT.WHATSAPP_WEB.BUTTONS.SHOW_QR');
  }
  return '';
});

// Any session with a linked device can be unlinked, including one WhatsApp keeps from connecting.
const canUnlink = computed(() =>
  ['connected', 'connecting', 'disconnected'].includes(status.value)
);

const scanSteps = computed(() => [
  t('INBOX_MGMT.WHATSAPP_WEB.STEPS.OPEN', { phone: inboxPhone.value }),
  t('INBOX_MGMT.WHATSAPP_WEB.STEPS.LINKED_DEVICES'),
  t('INBOX_MGMT.WHATSAPP_WEB.STEPS.SCAN'),
]);

let pollTimer = null;
let lastRequestId = 0;
let isUnmounted = false;

const getStatus = () => WhatsappWebSessionAPI.get(props.inbox.id);

// Every request replaces the pending poll and schedules the next one. Only the
// newest request's answer is applied, so a poll already in flight can't undo a click.
const sendRequest = async request => {
  clearTimeout(pollTimer);
  lastRequestId += 1;
  const requestId = lastRequestId;
  let response = null;
  try {
    response = await request();
  } catch {
    // Rails answers 503 gateway_unavailable when the gateway can't be reached.
  }
  if (requestId !== lastRequestId || isUnmounted) return;

  isUnavailable.value = !response;
  if (response) session.value = response.data;

  const interval =
    isSettling.value && !isUnavailable.value
      ? POLL_INTERVAL_SETTLING
      : POLL_INTERVAL_IDLE;
  pollTimer = setTimeout(() => sendRequest(getStatus), interval);
};

const submit = async request => {
  isSubmitting.value = true;
  await sendRequest(request);
  isSubmitting.value = false;
};

const connect = () =>
  submit(() => WhatsappWebSessionAPI.connect(props.inbox.id));

const disconnect = async () => {
  await submit(() => WhatsappWebSessionAPI.disconnect(props.inbox.id));
  disconnectDialogRef.value?.close();
};

onMounted(() => sendRequest(getStatus));
onBeforeUnmount(() => {
  isUnmounted = true;
  clearTimeout(pollTimer);
});
</script>

<template>
  <div
    class="flex flex-col gap-5 p-5 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-2"
  >
    <div class="flex flex-col gap-1">
      <h3 class="text-heading-3 text-n-slate-12">
        {{ t('INBOX_MGMT.WHATSAPP_WEB.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11">
        {{ t('INBOX_MGMT.WHATSAPP_WEB.DESCRIPTION', { phone: inboxPhone }) }}
      </p>
    </div>

    <Spinner
      v-if="!session && !isUnavailable"
      :size="16"
      class="text-n-slate-11"
    />

    <div
      v-if="session && !isUnavailable"
      role="status"
      class="flex flex-wrap gap-x-2 gap-y-1 items-center"
    >
      <Spinner v-if="showSpinner" :size="16" class="text-n-slate-11" />
      <span
        v-else
        class="rounded-full size-2 shrink-0"
        :class="STATUS_DOT_CLASSES[status]"
      />
      <span class="text-body-main font-medium text-n-slate-12">
        {{ statusLabel }}
      </span>
      <span
        v-if="status === 'connected' && session.push_name"
        class="text-body-main text-n-slate-11"
      >
        {{ session.push_name }}
      </span>
    </div>

    <Banner v-if="notice" color="amber">
      <div class="flex gap-3 items-start text-start">
        <Icon
          icon="i-lucide-triangle-alert"
          class="flex-shrink-0 size-4 mt-0.5"
        />
        <span>{{ notice }}</span>
      </div>
    </Banner>

    <div
      v-if="showQr && !isUnavailable"
      class="flex flex-col gap-6 sm:flex-row sm:items-start"
    >
      <img
        :src="qrImage"
        :alt="t('INBOX_MGMT.WHATSAPP_WEB.STATUS.PAIRING')"
        class="rounded-lg outline outline-1 outline-n-weak size-60 shrink-0"
      />
      <div class="flex flex-col gap-4">
        <ol class="flex flex-col gap-3 list-none">
          <li
            v-for="(step, index) in scanSteps"
            :key="step"
            class="flex gap-3 items-start"
          >
            <span
              class="flex justify-center items-center rounded-full size-6 shrink-0 bg-n-alpha-2 text-label-small text-n-slate-12 tabular-nums"
            >
              {{ index + 1 }}
            </span>
            <span class="pt-0.5 text-body-main text-n-slate-12">
              {{ step }}
            </span>
          </li>
        </ol>
        <p class="mb-0 text-label-small text-n-slate-11">
          {{ t('INBOX_MGMT.WHATSAPP_WEB.QR_REFRESH') }}
        </p>
      </div>
    </div>

    <div
      v-if="(connectLabel || canUnlink) && !isUnavailable"
      class="flex flex-wrap gap-2"
    >
      <Button
        v-if="connectLabel"
        :label="connectLabel"
        :is-loading="isSubmitting"
        :disabled="isSubmitting"
        @click="connect"
      />
      <Button
        v-if="canUnlink"
        ruby
        faded
        :label="t('INBOX_MGMT.WHATSAPP_WEB.BUTTONS.DISCONNECT')"
        @click="disconnectDialogRef.open()"
      />
    </div>

    <Dialog
      ref="disconnectDialogRef"
      type="alert"
      :title="t('INBOX_MGMT.WHATSAPP_WEB.DISCONNECT_CONFIRM.TITLE')"
      :description="
        replaceInstallationName(
          t('INBOX_MGMT.WHATSAPP_WEB.DISCONNECT_CONFIRM.DESCRIPTION')
        )
      "
      :confirm-button-label="
        t('INBOX_MGMT.WHATSAPP_WEB.DISCONNECT_CONFIRM.CONFIRM')
      "
      :cancel-button-label="
        t('INBOX_MGMT.WHATSAPP_WEB.DISCONNECT_CONFIRM.CANCEL')
      "
      :is-loading="isSubmitting"
      @confirm="disconnect"
    />
  </div>
</template>
