import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import ConversationCard from '../ConversationCard.vue';

const CURRENT_USER = { id: 7, name: 'Arif' };
const NOW = 1_700_000_000;

const defaultChat = {
  id: 1,
  status: 'open',
  labels: [],
  messages: [],
  priority: null,
  unread_count: 0,
  timestamp: NOW,
  created_at: NOW,
  meta: {},
};

const i18n = createI18n({
  legacy: false,
  locale: 'en',
  missingWarn: false,
  fallbackWarn: false,
  messages: {
    en: {
      CHAT_LIST: {
        WAITING: 'Waiting {time}',
        CHANNEL_LABEL: { WHATSAPP: 'WhatsApp', WEBSITE: 'Website' },
        CARD_STATUS: {
          AI_HANDLING: 'Tuntas AI is handling',
          HANDED_OFF: 'Handed off by Tuntas AI',
          ASSIGNED_TO_YOU: 'Assigned to you',
          UNASSIGNED: 'Unassigned',
        },
      },
    },
  },
});

const mountComponent = (chat, currentContact = {}, { inbox } = {}) => {
  const conversation = { ...defaultChat, ...chat };
  const store = createStore({
    getters: {
      getAllConversations: () => [conversation],
      getCurrentUser: () => CURRENT_USER,
    },
  });
  return shallowMount(ConversationCard, {
    props: {
      chat: conversation,
      currentContact: {
        name: 'Jane Doe',
        thumbnail: '',
        availability_status: 'offline',
        ...currentContact,
      },
      inbox: inbox || { id: 1, channel_type: 'Channel::Whatsapp' },
      showAssignee: true,
      showInboxName: true,
    },
    global: {
      plugins: [store, i18n],
      stubs: {
        'fluent-icon': true,
      },
    },
  });
};

describe('ConversationCard', () => {
  it('does not reserve the labels row when only a persisted SLA policy id is present', () => {
    const wrapper = mountComponent({ sla_policy_id: 1, applied_sla: null });

    expect(wrapper.findComponent({ name: 'CardLabels' }).exists()).toBe(false);
  });

  it('shows the labels row when an active applied SLA is present', () => {
    const wrapper = mountComponent({
      sla_policy_id: 1,
      applied_sla: { id: 1 },
    });

    expect(wrapper.findComponent({ name: 'CardLabels' }).exists()).toBe(true);
  });

  it('does not reserve the labels row when the contact is blocked', () => {
    const wrapper = mountComponent(
      {
        sla_policy_id: 1,
        applied_sla: { id: 1 },
      },
      { blocked: true }
    );

    expect(wrapper.findComponent({ name: 'CardLabels' }).exists()).toBe(false);
  });

  it('shows the conversation number as a three digit queue number with the channel', () => {
    const wrapper = mountComponent({ id: 31 });

    expect(wrapper.text()).toContain('#031');
    expect(wrapper.text()).toContain('WhatsApp');
  });

  it('marks a chat that waits for its first human reply as called, with its wait', () => {
    const wrapper = mountComponent({
      id: 31,
      waiting_since: Math.floor(Date.now() / 1000) - 134,
      agent_last_seen_at: 0,
      first_reply_created_at: 0,
    });

    expect(wrapper.text()).toMatch(/Waiting 02:1[34]/);
    expect(wrapper.find('.bg-n-display').text()).toBe('#031');
  });

  it('does not call once a human has replied', () => {
    const wrapper = mountComponent({
      waiting_since: NOW,
      first_reply_created_at: NOW + 10,
    });

    expect(wrapper.find('.bg-n-display').exists()).toBe(false);
  });

  it('says Tuntas AI is handling a pending chat', () => {
    const wrapper = mountComponent({ status: 'pending' });

    expect(wrapper.text()).toContain('Tuntas AI is handling');
    expect(wrapper.text()).not.toContain('Unassigned');
  });

  it('says when an open chat is unassigned or assigned to the current agent', () => {
    expect(mountComponent({ meta: {} }).text()).toContain('Unassigned');
    expect(
      mountComponent({
        meta: { assignee: { id: CURRENT_USER.id, name: 'Arif' } },
      }).text()
    ).toContain('Assigned to you');
  });
});
