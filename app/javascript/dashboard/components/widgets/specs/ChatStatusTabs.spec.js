import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import ChatStatusTabs from '../ChatStatusTabs.vue';

const updateUISettings = vi.fn();
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ updateUISettings }),
}));

const i18n = createI18n({
  legacy: false,
  locale: 'en',
  messages: {
    en: {
      CHAT_LIST: {
        STATUS_TABS_LABEL: 'Conversation status',
        CHAT_STATUS_FILTER_ITEMS: {
          open: { TEXT: 'Open' },
          pending: { TEXT: 'AI handling' },
          snoozed: { TEXT: 'Snoozed' },
          resolved: { TEXT: 'Resolved' },
        },
      },
    },
  },
});

const mountTabs = (props = {}) => {
  const dispatch = vi.fn();
  const store = createStore({
    getters: { getChatSortFilter: () => 'last_activity_at_desc' },
  });
  store.dispatch = dispatch;
  const wrapper = mount(ChatStatusTabs, {
    props: { activeStatus: 'open', counts: { open: 12, pending: 4 }, ...props },
    global: { plugins: [store, i18n] },
  });
  return { wrapper, dispatch };
};

describe('ChatStatusTabs', () => {
  beforeEach(() => updateUISettings.mockClear());

  it('shows the four statuses with counts for open and AI handling', () => {
    const { wrapper } = mountTabs();
    const tabs = wrapper.findAll('[role="tab"]');

    const labels = tabs.map(tab =>
      tab.findAll('span').map(span => span.text())
    );
    expect(labels).toEqual([
      ['Open', '12'],
      ['AI handling', '4'],
      ['Snoozed'],
      ['Resolved'],
    ]);
    expect(tabs[0].attributes('aria-selected')).toBe('true');
  });

  it('switches status, stores it and remembers it in the UI settings', async () => {
    const { wrapper, dispatch } = mountTabs();

    await wrapper.findAll('[role="tab"]')[1].trigger('click');

    expect(wrapper.emitted('changeFilter')[0]).toEqual(['pending', 'status']);
    expect(dispatch).toHaveBeenCalledWith('setChatStatusFilter', 'pending');
    expect(updateUISettings).toHaveBeenCalledWith({
      conversations_filter_by: {
        status: 'pending',
        order_by: 'last_activity_at_desc',
      },
    });
  });

  it('moves to the next tab with the arrow keys', async () => {
    const { wrapper } = mountTabs({ activeStatus: 'resolved' });

    await wrapper.findAll('[role="tab"]')[3].trigger('keydown', {
      key: 'ArrowRight',
    });

    expect(wrapper.emitted('changeFilter')[0]).toEqual(['open', 'status']);
  });

  it('does nothing when the active tab is clicked again', async () => {
    const { wrapper } = mountTabs();

    await wrapper.findAll('[role="tab"]')[0].trigger('click');

    expect(wrapper.emitted('changeFilter')).toBeUndefined();
  });
});
