<script setup>
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import { computed } from 'vue';

const props = defineProps({
  users: {
    type: Array,
    default: () => [],
  },
  limit: {
    type: Number,
    default: 4,
  },
});

const usersToDisplay = computed(() => props.users.slice(0, props.limit));
</script>

<template>
  <div class="flex">
    <span
      v-for="(user, index) in usersToDisplay"
      :key="user.id"
      :class="index ? 'ltr:-ml-2 rtl:-mr-2' : ''"
      class="inline-block text-white rounded-full"
    >
      <Avatar
        :name="user.name"
        :src="user.avatar_url"
        :size="28"
        class="[&>span]:outline [&>span]:outline-2 [&>span]:outline-n-solid-1"
        rounded-full
      />
    </span>
  </div>
</template>
