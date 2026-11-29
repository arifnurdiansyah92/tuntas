import Cookies from 'js-cookie';
import { IFrameHelper } from '../IFrameHelper';
import { computeHashForUserData } from '../cookieHelpers';

const user = {
  name: 'Rani Kusuma',
  email: 'rani@example.com',
  phone_number: '+6281234567890',
  identifier_hash: 'abc123',
};

describe('IFrameHelper.syncUser', () => {
  beforeEach(() => {
    window.$tuntas = {
      websiteToken: 'token',
      hasLoaded: true,
      identifier: 'customer-42',
      user,
    };
    Cookies.remove('cw_user_token');
    vi.spyOn(IFrameHelper, 'sendMessage').mockImplementation(() => {});
  });

  it('waits until the widget has loaded', () => {
    window.$tuntas.hasLoaded = false;

    IFrameHelper.syncUser();

    expect(IFrameHelper.sendMessage).not.toHaveBeenCalled();
  });

  it('sends the customer to the widget and remembers what it sent', () => {
    IFrameHelper.syncUser();

    expect(IFrameHelper.sendMessage).toHaveBeenCalledWith('set-user', {
      identifier: 'customer-42',
      user,
    });
    expect(Cookies.get('cw_user_token')).toBe(
      computeHashForUserData({ identifier: 'customer-42', user })
    );
  });

  it('sends nothing on the next page load when the details are unchanged', () => {
    IFrameHelper.syncUser();
    IFrameHelper.sendMessage.mockClear();

    IFrameHelper.syncUser();

    expect(IFrameHelper.sendMessage).not.toHaveBeenCalled();
  });

  it('sends again when the website passes new details', () => {
    IFrameHelper.syncUser();
    IFrameHelper.sendMessage.mockClear();

    window.$tuntas.user = { ...user, phone_number: '+6289876543210' };
    IFrameHelper.syncUser();

    expect(IFrameHelper.sendMessage).toHaveBeenCalledWith('set-user', {
      identifier: 'customer-42',
      user: window.$tuntas.user,
    });
  });

  it('does nothing without a customer', () => {
    window.$tuntas.user = undefined;

    IFrameHelper.syncUser();

    expect(IFrameHelper.sendMessage).not.toHaveBeenCalled();
  });
});

describe('IFrameHelper.events.loaded', () => {
  beforeEach(() => {
    window.$tuntas = {
      websiteToken: 'token',
      hasLoaded: false,
      identifier: 'customer-42',
      user,
      resetTriggered: true,
    };
    Cookies.remove('cw_user_token');
    vi.spyOn(IFrameHelper, 'sendMessage').mockImplementation(() => {});
    vi.spyOn(IFrameHelper, 'onLoad').mockImplementation(() => {});
    vi.spyOn(IFrameHelper, 'toggleCloseButton').mockImplementation(() => {});
  });

  it('identifies a customer that was passed before the widget loaded', () => {
    IFrameHelper.events.loaded({
      config: { authToken: 'auth', channelConfig: { widgetColor: '#0E7A5F' } },
    });

    expect(window.$tuntas.hasLoaded).toBe(true);
    expect(IFrameHelper.sendMessage).toHaveBeenCalledWith('set-user', {
      identifier: 'customer-42',
      user,
    });
  });
});
