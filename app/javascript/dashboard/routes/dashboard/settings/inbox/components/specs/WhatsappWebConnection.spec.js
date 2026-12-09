import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import QRCode from 'qrcode';
import WhatsappWebSessionAPI from 'dashboard/api/inbox/whatsappWebSession';
import WhatsappWebConnection from '../WhatsappWebConnection.vue';

withFullI18n();

vi.mock('dashboard/api/inbox/whatsappWebSession', () => ({
  default: { get: vi.fn(), connect: vi.fn(), disconnect: vi.fn() },
}));

vi.mock('qrcode', () => ({
  default: { toDataURL: vi.fn() },
}));

vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));

const sessionStatus = attributes => ({
  data: {
    id: '0b6f1c0e-6f8a-4c39-9d0e-3f1b2a7c9d10',
    status: 'not_paired',
    qr: null,
    qr_expires_at: null,
    phone: null,
    push_name: null,
    error: null,
    ...attributes,
  },
});

const DialogStub = {
  emits: ['confirm'],
  methods: { open() {}, close() {} },
  template: '<div />',
};

const findButton = (wrapper, label) =>
  wrapper.findAll('button').find(button => button.text() === label);

describe('WhatsappWebConnection', () => {
  let wrapper;

  const mountPanel = () => {
    wrapper = mount(WhatsappWebConnection, {
      props: { inbox: { id: 7, phone_number: '+6285000000001' } },
      global: { stubs: { Dialog: DialogStub } },
    });
  };

  beforeEach(() => {
    QRCode.toDataURL.mockResolvedValue('data:image/png;base64,qr-image');
  });

  afterEach(() => {
    wrapper?.unmount();
    wrapper = null;
    vi.useRealTimers();
  });

  it('renders the pairing QR code with the scan steps', async () => {
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({ status: 'pairing', qr: '2@pairing-ref,key,secret' })
    );

    mountPanel();
    await flushPromises();

    expect(WhatsappWebSessionAPI.get).toHaveBeenCalledWith(7);
    expect(QRCode.toDataURL).toHaveBeenCalledWith(
      '2@pairing-ref,key,secret',
      expect.any(Object)
    );
    expect(wrapper.find('img').attributes('src')).toBe(
      'data:image/png;base64,qr-image'
    );
    expect(wrapper.text()).toContain('Scan the QR code');
    expect(wrapper.text()).toContain(
      'Open WhatsApp on the phone that uses +62 850 0000 0001.'
    );
  });

  it('shows the linked number once connected', async () => {
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({
        status: 'connected',
        phone: '6285000000001',
        push_name: 'Toko Senandung',
      })
    );

    mountPanel();
    await flushPromises();

    expect(wrapper.text()).toContain('Connected as +62 850 0000 0001');
    expect(wrapper.text()).toContain('Toko Senandung');
    expect(wrapper.find('img').exists()).toBe(false);
    expect(findButton(wrapper, 'Unlink WhatsApp')).toBeDefined();
  });

  it('asks the gateway for a QR code when Show QR code is clicked', async () => {
    WhatsappWebSessionAPI.get.mockResolvedValue(sessionStatus());
    WhatsappWebSessionAPI.connect.mockResolvedValue(
      sessionStatus({ status: 'pairing' })
    );

    mountPanel();
    await flushPromises();
    expect(wrapper.text()).toContain('Not linked yet');

    await findButton(wrapper, 'Show QR code').trigger('click');
    await flushPromises();

    expect(WhatsappWebSessionAPI.connect).toHaveBeenCalledWith(7);
    expect(wrapper.text()).toContain('Preparing the QR code…');
  });

  it('explains that a scan came from another number', async () => {
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({ error: 'phone_mismatch' })
    );

    mountPanel();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'The phone you scanned with uses another number. Scan with the phone that uses +62 850 0000 0001.'
    );
    expect(findButton(wrapper, 'Show a new QR code')).toBeDefined();
  });

  it('offers to reconnect a disconnected session', async () => {
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({ status: 'disconnected', error: 'stream_replaced' })
    );
    WhatsappWebSessionAPI.connect.mockResolvedValue(
      sessionStatus({ status: 'connecting' })
    );

    mountPanel();
    await flushPromises();
    expect(wrapper.text()).toContain(
      'Another connection took over this session. Reconnect to continue.'
    );

    await findButton(wrapper, 'Reconnect').trigger('click');
    await flushPromises();

    expect(WhatsappWebSessionAPI.connect).toHaveBeenCalledWith(7);
    expect(wrapper.text()).toContain('Connecting to WhatsApp…');
  });

  it('lets an admin unlink a session that cannot connect', async () => {
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({ status: 'disconnected', error: 'temporary_ban' })
    );
    WhatsappWebSessionAPI.disconnect.mockResolvedValue(sessionStatus());

    mountPanel();
    await flushPromises();
    await findButton(wrapper, 'Unlink WhatsApp').trigger('click');
    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(WhatsappWebSessionAPI.disconnect).toHaveBeenCalledWith(7);
  });

  it('says when the WhatsApp gateway cannot be reached', async () => {
    WhatsappWebSessionAPI.get.mockRejectedValue({
      response: { status: 503, data: { error: 'gateway_unavailable' } },
    });

    mountPanel();
    await flushPromises();

    expect(wrapper.text()).toContain(
      "The WhatsApp connection service can't be reached right now."
    );
    expect(wrapper.find('button').exists()).toBe(false);
  });

  it('unlinks the number after confirmation', async () => {
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({ status: 'connected', phone: '6285000000001' })
    );
    WhatsappWebSessionAPI.disconnect.mockResolvedValue(sessionStatus());

    mountPanel();
    await flushPromises();
    await findButton(wrapper, 'Unlink WhatsApp').trigger('click');
    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(WhatsappWebSessionAPI.disconnect).toHaveBeenCalledWith(7);
    expect(wrapper.text()).toContain('Not linked yet');
  });

  it('polls every 2 seconds while pairing and stops when unmounted', async () => {
    vi.useFakeTimers();
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({ status: 'pairing' })
    );

    mountPanel();
    await flushPromises();
    expect(WhatsappWebSessionAPI.get).toHaveBeenCalledTimes(1);

    await vi.advanceTimersByTimeAsync(2000);
    expect(WhatsappWebSessionAPI.get).toHaveBeenCalledTimes(2);

    wrapper.unmount();
    wrapper = null;
    await vi.advanceTimersByTimeAsync(15000);
    expect(WhatsappWebSessionAPI.get).toHaveBeenCalledTimes(2);
  });

  it('polls every 15 seconds once connected', async () => {
    vi.useFakeTimers();
    WhatsappWebSessionAPI.get.mockResolvedValue(
      sessionStatus({ status: 'connected', phone: '6285000000001' })
    );

    mountPanel();
    await flushPromises();

    await vi.advanceTimersByTimeAsync(14000);
    expect(WhatsappWebSessionAPI.get).toHaveBeenCalledTimes(1);

    await vi.advanceTimersByTimeAsync(1000);
    expect(WhatsappWebSessionAPI.get).toHaveBeenCalledTimes(2);
  });
});
