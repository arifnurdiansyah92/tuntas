import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import WhatsappWeb from '../WhatsappWeb.vue';

const { replace, createChannel } = vi.hoisted(() => ({
  replace: vi.fn(),
  createChannel: vi.fn(),
}));

vi.mock('vue-router', () => ({ useRouter: () => ({ replace }) }));

const store = createStore({
  getters: {
    'inboxes/getUIFlags': () => ({ isCreating: false }),
    'globalConfig/get': () => ({}),
  },
  actions: {
    'inboxes/createChannel': (_, payload) => createChannel(payload),
  },
});

describe('WhatsappWeb', () => {
  it('creates a WhatsApp (Scan QR) inbox and moves on to adding agents', async () => {
    createChannel.mockResolvedValue({ id: 42 });
    const wrapper = mount(WhatsappWeb, { global: { plugins: [store] } });
    const [nameInput, phoneInput] = wrapper.findAll('input');

    await nameInput.setValue(' Toko Senandung ');
    await phoneInput.setValue('+6285000000001');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(createChannel).toHaveBeenCalledWith({
      name: 'Toko Senandung',
      channel: {
        type: 'whatsapp',
        phone_number: '+6285000000001',
        provider: 'whatsapp_web',
        provider_config: {},
      },
    });
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_add_agents',
      params: { page: 'new', inbox_id: 42 },
    });
  });

  it('asks for the number in international format', async () => {
    const wrapper = mount(WhatsappWeb, { global: { plugins: [store] } });
    const [nameInput, phoneInput] = wrapper.findAll('input');

    await nameInput.setValue('Toko Senandung');
    await phoneInput.setValue('085000000001');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(createChannel).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      'INBOX_MGMT.ADD.WHATSAPP.PHONE_NUMBER.ERROR'
    );
  });
});
