<script>
import { mapGetters } from 'vuex';
import { isEmptyObject } from 'widget/helpers/utils';
import { getRegexp } from 'shared/helpers/Validators';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import configMixin from 'widget/mixins/configMixin';
import {
  getPendingPreChatFields,
  STANDARD_FIELD_I18N_KEYS,
  usesDefaultLabel,
} from 'widget/helpers/preChatHelper';
import { FormKit, createInput } from '@formkit/vue';
import PhoneInput from 'widget/components/Form/PhoneInput.vue';
import WidgetButton from 'widget/components/WidgetButton.vue';

export default {
  components: {
    FormKit,
    WidgetButton,
  },
  mixins: [configMixin],
  props: {
    options: {
      type: Object,
      default: () => {},
    },
  },
  emits: ['submitPreChat'],
  setup() {
    const phoneInput = createInput(PhoneInput, {
      props: ['hasErrorInPhoneInput'],
    });
    const { formatMessage } = useMessageFormatter();

    return { formatMessage, phoneInput };
  },
  data() {
    return {
      locale: this.$root.$i18n.locale,
      hasErrorInPhoneInput: false,
      message: '',
      formValues: {},
    };
  },
  computed: {
    ...mapGetters({
      isCreating: 'conversation/getIsCreating',
      isConversationRouting: 'appConfig/getIsUpdatingRoute',
      activeCampaign: 'campaign/getActiveCampaign',
      currentUser: 'contacts/getCurrentUser',
    }),
    isCreatingConversation() {
      return this.isCreating || this.isConversationRouting;
    },
    hasActiveCampaign() {
      return !isEmptyObject(this.activeCampaign);
    },
    shouldShowHeaderMessage() {
      return (
        this.hasActiveCampaign ||
        (this.preChatFormEnabled && !!this.headerMessage)
      );
    },
    headerMessage() {
      if (this.preChatFormEnabled) {
        return this.options.preChatMessage;
      }
      if (this.hasActiveCampaign) {
        return this.$t('PRE_CHAT_FORM.CAMPAIGN_HEADER');
      }
      return '';
    },
    preChatFields() {
      return this.preChatFormEnabled ? this.options.preChatFields : [];
    },
    // Only what the contact does not have yet: the website's prefill and earlier answers are not asked again.
    enabledPreChatFields() {
      return getPendingPreChatFields(this.preChatFields, this.currentUser).map(
        field => ({
          ...field,
          type:
            field.name === 'phoneNumber'
              ? this.phoneInput
              : this.findFieldType(field.type),
        })
      );
    },
    conversationCustomAttributes() {
      let conversationAttributes = {};
      this.enabledPreChatFields.forEach(field => {
        if (field.field_type === 'conversation_attribute') {
          conversationAttributes = {
            ...conversationAttributes,
            [field.name]: this.getValue(field),
          };
        }
      });
      return conversationAttributes;
    },
    contactCustomAttributes() {
      let contactAttributes = {};
      this.enabledPreChatFields.forEach(field => {
        if (field.field_type === 'contact_attribute') {
          contactAttributes = {
            ...contactAttributes,
            [field.name]: this.getValue(field),
          };
        }
      });
      return contactAttributes;
    },
  },
  methods: {
    inputClass(input) {
      const { state, type } = input.context;
      if (type === 'phoneInput') {
        this.hasErrorInPhoneInput = state.invalid;
      }
      return '';
    },
    isContactFieldRequired(field) {
      return this.preChatFields.find(option => option.name === field).required;
    },
    standardFieldKey(name) {
      return STANDARD_FIELD_I18N_KEYS[name];
    },
    // Inboxes that kept the English default labels get the widget's own translation.
    getLabel(field) {
      if (usesDefaultLabel(field)) {
        return this.$t(
          `PRE_CHAT_FORM.FIELDS.${this.standardFieldKey(field.name)}.LABEL`
        );
      }
      return field.label;
    },
    getPlaceHolder(field) {
      if (field.placeholder) return field.placeholder;
      if (field.field_type === 'standard') {
        return this.$t(
          `PRE_CHAT_FORM.FIELDS.${this.standardFieldKey(field.name)}.PLACEHOLDER`
        );
      }
      return '';
    },
    getValue({ name, type }) {
      if (type === 'select') {
        return this.enabledPreChatFields.find(option => option.name === name)
          .values[this.formValues[name]];
      }
      return this.formValues[name] || null;
    },
    getRequiredMessage({ name, field_type: fieldType }) {
      if (fieldType === 'standard') {
        return this.$t(
          `PRE_CHAT_FORM.FIELDS.${this.standardFieldKey(name)}.REQUIRED_ERROR`
        );
      }
      return this.$t('PRE_CHAT_FORM.REQUIRED');
    },
    getValidation({ type, name, field_type, regex_pattern }) {
      const regex = regex_pattern ? getRegexp(regex_pattern) : null;
      // FormKit caches the RegExp and calls .test() across keystrokes, so
      // drop stateful g/y flags to stop lastIndex mutation flipping validity.
      const matchRegex = regex
        ? new RegExp(regex.source, regex.flags.replace(/[gy]/g, ''))
        : null;
      const validations = {
        emailAddress: 'email',
        phoneNumber: ['startsWithPlus', 'isValidPhoneNumber'],
        url: 'url',
        date: 'date',
        text: null,
        select: null,
        number: null,
        checkbox: false,
        contact_attribute: matchRegex ? [['matches', matchRegex]] : null,
        conversation_attribute: matchRegex ? [['matches', matchRegex]] : null,
      };
      const validationKeys = Object.keys(validations);
      const isRequired = this.isContactFieldRequired(name);
      const requiredRule = type === 'checkbox' ? 'accepted' : 'required';
      const baseRules = isRequired ? [[requiredRule]] : [['optional']];

      if (
        !validationKeys.includes(name) &&
        !validationKeys.includes(type) &&
        !validationKeys.includes(field_type)
      ) {
        return '';
      }

      const validationType =
        validations[type] || validations[name] || validations[field_type];
      if (!validationType) return baseRules;

      // Normalise into array-of-arrays so RegExp objects in `['matches', regex]`
      // survive without being stringified by FormKit.
      const extraRules = Array.isArray(validationType)
        ? validationType.map(rule => (Array.isArray(rule) ? rule : [rule]))
        : [[validationType]];

      return baseRules.concat(extraRules);
    },
    findFieldType(type) {
      if (type === 'link') {
        return 'url';
      }
      if (type === 'list') {
        return 'select';
      }

      return type;
    },
    getOptions(item) {
      if (item.type === 'select') {
        let values = {};
        item.values.forEach((value, index) => {
          values = {
            ...values,
            [index]: value,
          };
        });
        return values;
      }
      return {};
    },
    onSubmit() {
      const { emailAddress, fullName, phoneNumber, message } = this.formValues;
      this.$emit('submitPreChat', {
        fullName,
        phoneNumber,
        emailAddress,
        message,
        activeCampaignId: this.activeCampaign.id,
        conversationCustomAttributes: this.conversationCustomAttributes,
        contactCustomAttributes: this.contactCustomAttributes,
      });
    },
  },
};
</script>

<template>
  <!-- The form's own submit button stays hidden; WidgetButton below submits it. -->
  <FormKit
    v-model="formValues"
    type="form"
    form-class="prechat-form flex flex-col flex-1 w-full gap-4 p-4 overflow-y-auto [&>*]:shrink-0"
    :incomplete-message="false"
    :submit-attrs="{
      inputClass: 'hidden',
      wrapperClass: 'hidden',
    }"
    @submit="onSubmit"
  >
    <div
      v-if="shouldShowHeaderMessage"
      v-dompurify-html="formatMessage(headerMessage, false)"
      class="text-sm leading-5 text-n-slate-11 [&>p>.link]:text-n-slate-12 [&>p>.link]:underline"
    />
    <!-- Why do the v-bind shenanigan? Because Formkit API is really bad.
    If we just pass the options as is even with null or undefined or false,
    it assumes we are trying to make a multicheckbox. This is the best we have for now -->
    <FormKit
      v-for="item in enabledPreChatFields"
      :key="item.name"
      :name="item.name"
      :type="item.type"
      :label="getLabel(item)"
      :placeholder="getPlaceHolder(item)"
      :validation="getValidation(item)"
      v-bind="
        item.type === 'select'
          ? {
              options: getOptions(item),
            }
          : undefined
      "
      label-class="text-sm font-medium leading-5 text-n-slate-12"
      :input-class="context => inputClass(context)"
      :validation-messages="{
        startsWithPlus: $t(
          'PRE_CHAT_FORM.FIELDS.PHONE_NUMBER.DIAL_CODE_VALID_ERROR'
        ),
        isValidPhoneNumber: $t('PRE_CHAT_FORM.FIELDS.PHONE_NUMBER.VALID_ERROR'),
        email: $t('PRE_CHAT_FORM.FIELDS.EMAIL_ADDRESS.VALID_ERROR'),
        url: $t('PRE_CHAT_FORM.URL_ERROR'),
        required: getRequiredMessage(item),
        accepted: $t('PRE_CHAT_FORM.REQUIRED'),
        matches: item.regex_cue
          ? item.regex_cue
          : $t('PRE_CHAT_FORM.REGEX_ERROR'),
      }"
      :has-error-in-phone-input="hasErrorInPhoneInput"
    >
      <template v-if="item.type !== 'checkbox'" #label="context">
        <label
          :for="context.id"
          class="flex items-baseline gap-1.5 py-0 text-sm font-medium leading-5 text-n-slate-12"
        >
          {{ context.label }}
          <span
            v-if="!isContactFieldRequired(item.name)"
            class="text-[13px] font-normal text-n-slate-10"
          >
            {{ $t('PRE_CHAT_FORM.OPTIONAL') }}
          </span>
        </label>
      </template>
    </FormKit>
    <FormKit
      v-if="!hasActiveCampaign"
      name="message"
      type="textarea"
      label-class="text-sm font-medium leading-5 text-n-slate-12"
      :input-class="context => inputClass(context)"
      :label="$t('PRE_CHAT_FORM.FIELDS.MESSAGE.LABEL')"
      :placeholder="$t('PRE_CHAT_FORM.FIELDS.MESSAGE.PLACEHOLDER')"
      validation="required"
      :validation-messages="{
        required: $t('PRE_CHAT_FORM.FIELDS.MESSAGE.ERROR'),
      }"
    />

    <WidgetButton
      type="submit"
      block
      class="mt-1"
      :loading="isCreatingConversation"
    >
      {{ $t('START_CONVERSATION') }}
    </WidgetButton>
  </FormKit>
</template>

<style lang="scss">
.prechat-form {
  .formkit-outer {
    @apply flex flex-col gap-1.5;

    .formkit-label {
      @apply py-0;
    }

    .formkit-inner input[type='checkbox'] {
      @apply size-4 m-0;
    }

    &[data-invalid] {
      .formkit-inner input,
      .formkit-inner textarea,
      .formkit-inner select {
        @apply border-n-ruby-9 focus-visible:border-n-ruby-9 focus-visible:ring-n-ruby-9/20;
      }
    }
  }

  .formkit-wrapper {
    @apply flex flex-col gap-1.5;
  }

  .formkit-outer[data-type='checkbox'] .formkit-wrapper {
    @apply flex-row items-center gap-2;
  }

  .formkit-messages {
    @apply list-none m-0 p-0;
  }

  [data-invalid] .formkit-message,
  .formkit-message {
    @apply flex items-center gap-1 text-[13px] font-medium leading-5 text-n-ruby-11;
  }
}
</style>
