<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useToggle } from '@vueuse/core';
import WidgetHead from './WidgetHead.vue';
import WidgetBody from './WidgetBody.vue';
import WidgetFooter from './WidgetFooter.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import Code from 'dashboard/components/Code.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { useBranding } from 'shared/composables/useBranding';
import { useMapGetter } from 'dashboard/composables/store';

const props = defineProps({
  welcomeHeading: {
    type: String,
    default: '',
  },
  welcomeTagline: {
    type: String,
    default: '',
  },
  websiteName: {
    type: String,
    required: true,
  },
  logo: {
    type: String,
    default: '',
  },
  isOnline: {
    type: Boolean,
    default: true,
  },
  replyTime: {
    type: String,
    default: '',
  },
  color: {
    type: String,
    default: '',
  },
  widgetBubblePosition: {
    type: String,
    default: '',
  },
  widgetBubbleLauncherTitle: {
    type: String,
    default: '',
  },
  widgetBubbleType: {
    type: String,
    default: '',
  },
  webWidgetScript: {
    type: String,
    default: '',
  },
});

const { t } = useI18n();
const { replaceInstallationName } = useBranding();
const globalConfig = useMapGetter('globalConfig/get');

const isChatMode = ref(false);
const [isWidgetVisible, toggleWidget] = useToggle(true);

const activeTabIndex = ref(0);

const tabs = computed(() => [
  {
    label: t(
      'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_VIEW_OPTION.PREVIEW'
    ),
  },
  {
    label: t(
      'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_VIEW_OPTION.SCRIPT'
    ),
  },
]);

const isPreviewTab = computed(() => activeTabIndex.value === 0);

const codeBoxClass =
  'p-3 rounded-lg bg-n-slate-2 [&_code]:!bg-n-slate-2 min-w-0 overflow-auto [&_pre]:whitespace-pre-wrap [&_pre]:break-words [&_code]:whitespace-pre-wrap';

const scriptOptions = computed(() => ({
  position: props.widgetBubblePosition,
  type: props.widgetBubbleType,
  launcherTitle: props.widgetBubbleLauncherTitle,
}));

// Inserts `window.tuntasSettings = ...` right after the opening <script> tag of the inbox's installation code.
const withSettings = settings => {
  const script = props.webWidgetScript;
  return (
    script.substring(0, 13) +
    t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_SETTINGS', { options: settings }) +
    script.substring(13)
  );
};

const widgetScript = computed(() => {
  if (!props.webWidgetScript) return '';
  return withSettings(JSON.stringify(scriptOptions.value));
});

// Placeholders the website's server replaces with the logged-in customer (identifier_hash: HMAC-SHA256 of the
// identifier with the inbox's secret key). The widget applies them through setUser once it has loaded.
const exampleCustomer = {
  identifier: 'CUSTOMER_ID',
  identifier_hash: 'HMAC_SHA256_OF_CUSTOMER_ID',
  name: 'Customer Name',
  email: 'customer@example.com',
  phone_number: '+6281234567890',
};

const loggedInScript = computed(() => {
  if (!props.webWidgetScript) return '';
  const settings = JSON.stringify(
    { ...scriptOptions.value, user: exampleCustomer },
    null,
    2
  )
    .split('\n')
    .join('\n      ');
  return withSettings(settings);
});

const { identifier, ...exampleDetails } = exampleCustomer;
const setUserScript = `window.$tuntas.setUser('${identifier}', ${JSON.stringify(
  exampleDetails,
  null,
  2
)});

window.$tuntas.reset();`;

const replyTimeText = computed(() => {
  switch (props.replyTime) {
    case 'in_a_few_minutes':
      return t('INBOX_MGMT.WIDGET_BUILDER.REPLY_TIME.IN_A_FEW_MINUTES');
    case 'in_a_day':
      return t('INBOX_MGMT.WIDGET_BUILDER.REPLY_TIME.IN_A_DAY');
    default:
      return t('INBOX_MGMT.WIDGET_BUILDER.REPLY_TIME.IN_A_FEW_HOURS');
  }
});

const getWidgetConfig = computed(() => ({
  welcomeHeading: props.welcomeHeading,
  welcomeTagline: props.welcomeTagline,
  websiteName: props.websiteName,
  logo: props.logo,
  isDefaultScreen: !isChatMode.value,
  isOnline: props.isOnline,
  replyTime: replyTimeText.value,
  color: props.color,
}));

const getBubblePositionStyle = computed(() => ({
  justifyContent: props.widgetBubblePosition === 'left' ? 'start' : 'end',
}));

const isBubbleExpanded = computed(
  () => !isWidgetVisible.value && props.widgetBubbleType === 'expanded_bubble'
);

const getWidgetBubbleLauncherTitle = computed(() =>
  isWidgetVisible.value || props.widgetBubbleType === 'standard'
    ? ' '
    : props.widgetBubbleLauncherTitle
);

const handleTabChange = tab => {
  activeTabIndex.value = tabs.value.findIndex(item => item.label === tab.label);
};

const handleToggleWidget = () => {
  toggleWidget();
  if (isWidgetVisible.value) {
    isChatMode.value = false;
  }
};
</script>

<template>
  <div class="flex flex-col h-full min-h-0 flex-1">
    <div class="flex items-center justify-between mb-6 flex-shrink-0">
      <TabBar
        :tabs="tabs"
        :initial-active-tab="activeTabIndex"
        @tab-changed="handleTabChange"
      />

      <div v-if="isPreviewTab" class="flex items-center gap-2">
        <span class="text-heading-3 text-n-slate-11">
          {{ $t('INBOX_MGMT.WIDGET_BUILDER.WIDGET_SCREEN.CHAT') }}
        </span>
        <Switch v-model="isChatMode" />
      </div>
    </div>

    <div class="flex-1 min-h-0 flex flex-col">
      <div
        v-if="isPreviewTab"
        class="flex-1 flex flex-col items-center justify-end pb-4"
      >
        <div
          v-if="isWidgetVisible"
          class="widget-wrapper flex flex-1 flex-shrink-0 flex-col justify-between rounded-lg shadow-md bg-n-slate-2 dark:bg-n-solid-1 h-[31.25rem] w-80 mb-4"
        >
          <WidgetHead :config="getWidgetConfig" />
          <div>
            <WidgetBody
              v-if="!getWidgetConfig.isDefaultScreen"
              :config="getWidgetConfig"
            />
            <WidgetFooter :config="getWidgetConfig" />
            <div class="py-2.5 flex justify-center">
              <a
                class="items-center gap-0.5 text-n-slate-11 cursor-pointer flex filter grayscale opacity-90 hover:grayscale-0 hover:opacity-100 text-xxs"
              >
                <img
                  class="max-w-2.5 max-h-2.5"
                  :src="globalConfig.logoThumbnail"
                />
                <span>
                  {{
                    replaceInstallationName(
                      $t('INBOX_MGMT.WIDGET_BUILDER.BRANDING_TEXT')
                    )
                  }}
                </span>
              </a>
            </div>
          </div>
        </div>

        <div class="flex w-[320px]" :style="getBubblePositionStyle">
          <button
            class="relative flex items-center justify-center rounded-full cursor-pointer"
            :style="{ background: props.color }"
            :class="
              isBubbleExpanded
                ? 'w-auto font-medium text-base text-white dark:text-white h-12 px-4'
                : 'w-16 h-16'
            "
            @click="handleToggleWidget"
          >
            <img
              v-if="!isWidgetVisible"
              src="~dashboard/assets/images/bubble-logo.svg"
              alt=""
              draggable="false"
              class="w-6 h-6 mx-auto"
            />
            <div v-if="isBubbleExpanded" class="ltr:pl-2.5 rtl:pr-2.5">
              {{ getWidgetBubbleLauncherTitle }}
            </div>
            <div v-if="isWidgetVisible" class="relative">
              <div
                class="absolute w-0.5 h-8 rotate-45 -translate-y-1/2 bg-white"
              />
              <div
                class="absolute w-0.5 h-8 -rotate-45 -translate-y-1/2 bg-white"
              />
            </div>
          </button>
        </div>
      </div>

      <div v-else class="flex flex-col flex-1 min-w-0 gap-6 overflow-auto">
        <section class="flex flex-col gap-2">
          <h3 class="text-sm font-medium text-n-slate-12">
            {{ $t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_GUIDE.INSTALL_TITLE') }}
          </h3>
          <p class="text-[13px] leading-5 text-n-slate-11">
            {{
              $t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_GUIDE.INSTALL_DESCRIPTION')
            }}
          </p>
          <div :class="codeBoxClass">
            <Code
              :script="widgetScript"
              lang="html"
              class="!text-start"
              :codepen-title="`${websiteName} - Tuntas Widget Test`"
              enable-code-pen
            />
          </div>
        </section>

        <section class="flex flex-col gap-2">
          <h3 class="text-sm font-medium text-n-slate-12">
            {{ $t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_GUIDE.LOGGED_IN_TITLE') }}
          </h3>
          <p class="text-[13px] leading-5 text-n-slate-11">
            {{
              $t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_GUIDE.LOGGED_IN_DESCRIPTION')
            }}
          </p>
          <div :class="codeBoxClass">
            <Code :script="loggedInScript" lang="html" class="!text-start" />
          </div>
          <p class="text-[13px] leading-5 text-n-slate-11">
            {{ $t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_GUIDE.IDENTITY_HASH') }}
          </p>
          <p class="text-[13px] leading-5 text-n-slate-11">
            {{ $t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_GUIDE.LATER_LOGIN') }}
          </p>
          <div :class="codeBoxClass">
            <Code
              :script="setUserScript"
              lang="javascript"
              class="!text-start"
            />
          </div>
        </section>
      </div>
    </div>
  </div>
</template>
