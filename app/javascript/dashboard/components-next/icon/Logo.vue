<script setup>
import { useAttrs } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';

const attrs = useAttrs();
const globalConfig = useMapGetter('globalConfig/get');
</script>

<template>
  <img
    v-if="globalConfig.logoThumbnail"
    v-bind="attrs"
    :src="globalConfig.logoThumbnail"
  />
  <svg
    v-else
    v-once
    v-bind="attrs"
    width="16"
    height="16"
    viewBox="0 0 120 120"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
  >
    <rect width="120" height="120" rx="30" fill="#0E1412" />
    <g transform="translate(15 6.75) scale(0.75)">
      <path
        d="M26 34V62A17 17 0 0 0 60 62V58A17 17 0 0 1 94 58V80"
        stroke="#F5F1EA"
        stroke-width="16"
        stroke-linejoin="round"
      />
      <circle cx="94" cy="99" r="9" fill="#E5A019" />
    </g>
  </svg>
</template>
