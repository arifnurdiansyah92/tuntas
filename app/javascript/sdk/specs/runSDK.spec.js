import { IFrameHelper } from '../IFrameHelper';
import '../../entrypoints/sdk';

vi.mock('../IFrameHelper', () => ({
  IFrameHelper: {
    createFrame: vi.fn(),
    syncUser: vi.fn(),
    sendMessage: vi.fn(),
    getAppFrame: vi.fn(),
    getUrl: vi.fn(),
    events: { toggleBubble: vi.fn() },
  },
}));

const run = () =>
  window.tuntasSDK.run({
    baseUrl: 'https://chat.example.com',
    websiteToken: 'token',
  });

describe('tuntasSettings.user', () => {
  beforeEach(() => {
    delete window.$tuntas;
    window.tuntasSettings = {};
  });

  it('starts the widget with the logged-in customer the website passed', () => {
    window.tuntasSettings = {
      user: {
        identifier: 'customer-42',
        identifier_hash: 'abc123',
        name: 'Rani Kusuma',
        email: 'rani@example.com',
        phone_number: '+6281234567890',
        custom_attributes: { plan: 'premium' },
      },
    };

    run();

    expect(window.$tuntas.identifier).toBe('customer-42');
    expect(window.$tuntas.user).toEqual({
      identifier_hash: 'abc123',
      name: 'Rani Kusuma',
      email: 'rani@example.com',
      phone_number: '+6281234567890',
      custom_attributes: { plan: 'premium' },
    });
    expect(IFrameHelper.syncUser).toHaveBeenCalled();
    expect(IFrameHelper.createFrame).toHaveBeenCalled();
  });

  it('still loads the widget for an invalid customer object', () => {
    window.tuntasSettings = { user: { name: 'Without identifier' } };
    const consoleError = vi
      .spyOn(console, 'error')
      .mockImplementation(() => {});

    run();

    expect(window.$tuntas.user).toBeUndefined();
    expect(IFrameHelper.createFrame).toHaveBeenCalled();
    expect(consoleError).toHaveBeenCalledWith(
      expect.stringContaining('tuntasSettings.user ignored')
    );
  });

  it('loads anonymously without a customer', () => {
    run();

    expect(window.$tuntas.user).toBeUndefined();
    expect(IFrameHelper.syncUser).not.toHaveBeenCalled();
  });
});

describe('$tuntas.setUser', () => {
  beforeEach(() => {
    delete window.$tuntas;
    window.tuntasSettings = {};
    run();
  });

  it('identifies a customer who logs in after the page loaded', () => {
    window.$tuntas.setUser('customer-7', { name: 'Budi', email: 'b@x.id' });

    expect(window.$tuntas.identifier).toBe('customer-7');
    expect(window.$tuntas.user).toEqual({ name: 'Budi', email: 'b@x.id' });
    expect(IFrameHelper.syncUser).toHaveBeenCalled();
  });

  it('rejects a call without an identifier or details', () => {
    expect(() => window.$tuntas.setUser(undefined, { name: 'x' })).toThrow(
      'Identifier should be a string or a number'
    );
    expect(() => window.$tuntas.setUser('id', {})).toThrow(
      'User object should have one of the keys'
    );
  });

  it('forgets the customer on reset so the reloaded widget stays anonymous', () => {
    IFrameHelper.getAppFrame.mockReturnValue({ src: '' });
    window.$tuntas.hasLoaded = true;
    window.$tuntas.setUser('customer-7', { name: 'Budi' });

    window.$tuntas.reset();

    expect(window.$tuntas.user).toBeUndefined();
    expect(window.$tuntas.identifier).toBeUndefined();
    expect(window.$tuntas.hasLoaded).toBe(false);
  });
});
