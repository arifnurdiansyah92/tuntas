<script setup>
import { ref, computed, watch, useTemplateRef, nextTick, unref } from 'vue';
import { useI18n } from 'vue-i18n';
import countriesList from 'shared/constants/countries.js';
import {
  getActiveCountryCode,
  getActiveDialCode,
} from 'shared/components/PhoneInput/helper';

const { context } = defineProps({
  context: {
    type: Object,
    default: () => ({}),
  },
});

const localValue = ref(context.value || '');

const selectedIndex = ref(-1);
const showDropdown = ref(false);
const searchCountry = ref('');
const activeCountryCode = ref(getActiveCountryCode());
const activeDialCode = ref(getActiveDialCode());
const phoneNumber = ref('');

const dropdownRef = useTemplateRef('dropdownRef');
const searchbarRef = useTemplateRef('searchbarRef');

const placeholder = computed(() => context?.attrs?.placeholder || '');
const hasErrorInPhoneInput = computed(() => context?.state?.invalid);
const { t } = useI18n();
const dropdownFirstItemName = computed(() =>
  activeCountryCode.value
    ? t('PRE_CHAT_FORM.FIELDS.PHONE_NUMBER.CLEAR_SELECTION')
    : t('PRE_CHAT_FORM.FIELDS.PHONE_NUMBER.SELECT_COUNTRY')
);
const countries = computed(() => [
  {
    name: dropdownFirstItemName.value,
    dial_code: '',
    emoji: '',
    id: '',
  },
  ...countriesList,
]);

const items = computed(() => {
  return countries.value.filter(country => {
    const { name, dial_code, id } = country;
    const search = searchCountry.value.toLowerCase();
    return (
      name.toLowerCase().includes(search) ||
      dial_code.toLowerCase().includes(search) ||
      id.toLowerCase().includes(search)
    );
  });
});

const activeCountry = computed(() => {
  return countries.value.find(
    country => country.id === activeCountryCode.value
  );
});

watch(items, newItems => {
  if (newItems.length < selectedIndex.value + 1) {
    // Reset the selected index to 0 if the new items length is less than the selected index.
    selectedIndex.value = 0;
  }
});

function setContextValue(code) {
  const safeCode = unref(code);
  // This function is used to set the context value.
  // The context value is used to set the value of the phone number field in the pre-chat form.
  localValue.value = `${safeCode}${phoneNumber.value}`;
  context.node.input(localValue.value);
}

function onChange(e) {
  phoneNumber.value = e.target.value;
  // This function is used to set the context value when the user types in the phone number field.
  setContextValue(activeDialCode.value);
}

function focusedOrActiveItem(className) {
  // This function is used to get the focused or active item in the dropdown.
  if (!showDropdown.value) return [];
  return Array.from(
    dropdownRef.value?.querySelectorAll(
      `div.country-dropdown div.country-dropdown--item.${className}`
    )
  );
}

function scrollToFocusedOrActiveItem(item) {
  // This function is used to scroll the dropdown to the focused or active item.
  const focusedOrActiveItemLocal = item;
  if (focusedOrActiveItemLocal.length > 0) {
    const dropdown = dropdownRef.value;
    const dropdownHeight = dropdown.clientHeight;
    const itemTop = focusedOrActiveItemLocal[0]?.offsetTop;
    const itemHeight = focusedOrActiveItemLocal[0]?.offsetHeight;
    const scrollPosition = itemTop - dropdownHeight / 2 + itemHeight / 2;
    dropdown.scrollTo({
      top: scrollPosition,
      behavior: 'auto',
    });
  }
}

function adjustScroll() {
  nextTick(() => {
    scrollToFocusedOrActiveItem(focusedOrActiveItem('focus'));
  });
}

function adjustSelection(direction) {
  if (!showDropdown.value) return;
  const maxIndex = items.value.length - 1;
  if (direction === 'up') {
    selectedIndex.value =
      selectedIndex.value <= 0 ? maxIndex : selectedIndex.value - 1;
  } else if (direction === 'down') {
    selectedIndex.value =
      selectedIndex.value >= maxIndex ? 0 : selectedIndex.value + 1;
  }
  adjustScroll();
}

function moveSelectionUp() {
  adjustSelection('up');
}
function moveSelectionDown() {
  adjustSelection('down');
}

function closeDropdown() {
  selectedIndex.value = -1;
  showDropdown.value = false;
}

function onSelectCountry(country) {
  activeCountryCode.value = country.id;
  searchCountry.value = '';
  activeDialCode.value = country.dial_code ? country.dial_code : '';
  setContextValue(country.dial_code);
  closeDropdown();
}

function toggleCountryDropdown() {
  showDropdown.value = !showDropdown.value;
  selectedIndex.value = -1;
  if (showDropdown.value) {
    nextTick(() => {
      searchbarRef.value.focus();
      // This is used to scroll the dropdown to the active item.
      scrollToFocusedOrActiveItem(focusedOrActiveItem('active'));
    });
  }
}

function onSelect() {
  if (!showDropdown.value || selectedIndex.value === -1) return;
  onSelectCountry(items.value[selectedIndex.value]);
}
</script>

<template>
  <div class="relative phone-input--wrap">
    <div
      class="flex items-center w-full h-9 overflow-hidden text-sm border border-solid rounded-lg shadow-sm phone-input bg-n-solid-1 text-n-slate-12 transition-[border-color,box-shadow] duration-150 focus-within:ring-[3px]"
      :class="
        hasErrorInPhoneInput
          ? 'border-n-ruby-9 focus-within:ring-n-ruby-9/20'
          : 'border-n-strong focus-within:border-[color:var(--widget-color)] focus-within:ring-[color:var(--widget-ring)]'
      "
    >
      <button
        type="button"
        class="flex items-center justify-between h-full gap-1 px-2.5 shrink-0 outline-none ltr:border-r rtl:border-l border-solid border-n-strong bg-n-slate-2 text-n-slate-12 hover:bg-n-slate-3 focus-visible:bg-n-slate-3"
        :aria-label="$t('PRE_CHAT_FORM.FIELDS.PHONE_NUMBER.DROPDOWN_SEARCH')"
        :aria-expanded="showDropdown"
        @click="toggleCountryDropdown"
      >
        <span v-if="activeCountry.id" class="text-[13px] font-medium">
          {{ activeCountry.id }}
        </span>
        <span v-else class="i-lucide-globe size-4 text-n-slate-11" />
        <span class="i-lucide-chevron-down size-3.5 text-n-slate-10" />
      </button>
      <span
        v-if="activeDialCode"
        class="ltr:pl-2.5 rtl:pr-2.5 text-sm text-n-slate-11 shrink-0"
      >
        {{ activeDialCode }}
      </span>
      <input
        :id="context.id"
        :value="phoneNumber"
        type="tel"
        inputmode="tel"
        autocomplete="tel-national"
        class="w-full h-full px-2.5 text-sm bg-transparent border-0 outline-none reset-base text-n-slate-12 placeholder:text-n-slate-10"
        name="phoneNumber"
        :placeholder="placeholder"
        @input="onChange"
        @blur="context.blurHandler"
      />
    </div>
    <div
      v-if="showDropdown"
      ref="dropdownRef"
      v-on-clickaway="closeDropdown"
      class="absolute z-10 w-full h-48 p-1 overflow-y-auto border border-solid rounded-lg shadow-md country-dropdown border-n-strong bg-n-solid-1 text-n-slate-12 top-11 min-w-24 max-w-[16rem]"
      @keydown.up="moveSelectionUp"
      @keydown.down="moveSelectionDown"
      @keydown.enter="onSelect"
    >
      <div class="sticky top-0 pb-1 bg-n-solid-1">
        <input
          ref="searchbarRef"
          v-model="searchCountry"
          type="text"
          :placeholder="$t('PRE_CHAT_FORM.FIELDS.PHONE_NUMBER.DROPDOWN_SEARCH')"
          class="w-full px-2.5 text-sm border border-solid rounded-md outline-none reset-base h-8 border-n-strong bg-n-solid-1 text-n-slate-12 placeholder:text-n-slate-10 focus-visible:border-[color:var(--widget-color)]"
        />
      </div>
      <div
        v-for="(country, index) in items"
        :key="index"
        class="flex items-center h-8 gap-2 px-2 rounded-md cursor-pointer country-dropdown--item text-n-slate-12 hover:bg-n-slate-3"
        :class="[
          country.id === activeCountryCode && 'active font-medium',
          index === selectedIndex && 'focus bg-n-slate-3',
        ]"
        @click="onSelectCountry(country)"
      >
        <span class="text-sm leading-5 truncate">
          {{ country.name }}
        </span>
        <span class="text-xs ltr:ml-auto rtl:mr-auto text-n-slate-11">
          {{ country.dial_code }}
        </span>
      </div>
      <div v-if="items.length === 0">
        <span
          class="flex justify-center mt-4 text-sm text-center text-n-slate-11"
        >
          {{ $t('PRE_CHAT_FORM.FIELDS.PHONE_NUMBER.DROPDOWN_EMPTY') }}
        </span>
      </div>
    </div>
  </div>
</template>
