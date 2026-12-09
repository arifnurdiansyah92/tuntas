import whatsappWebSessionAPI from '../../inbox/whatsappWebSession';
import ApiClient from '../../ApiClient';

describe('#WhatsappWebSessionAPI', () => {
  it('creates correct instance', () => {
    expect(whatsappWebSessionAPI).toBeInstanceOf(ApiClient);
    expect(whatsappWebSessionAPI).toHaveProperty('get');
    expect(whatsappWebSessionAPI).toHaveProperty('connect');
    expect(whatsappWebSessionAPI).toHaveProperty('disconnect');
  });

  describe('API calls', () => {
    const originalAxios = window.axios;
    const originalPathname = window.location.pathname;
    const axiosMock = {
      get: vi.fn(() => Promise.resolve()),
      post: vi.fn(() => Promise.resolve()),
      delete: vi.fn(() => Promise.resolve()),
    };

    beforeEach(() => {
      window.axios = axiosMock;
      window.history.pushState({}, '', '/app/accounts/1/settings/inboxes/7');
    });

    afterEach(() => {
      window.axios = originalAxios;
      window.history.pushState({}, '', originalPathname);
    });

    it('#get reads the session status of the inbox', () => {
      whatsappWebSessionAPI.get(7);
      expect(axiosMock.get).toHaveBeenCalledWith(
        '/api/v1/accounts/1/inboxes/7/whatsapp_web_session'
      );
    });

    it('#connect starts or resumes the session', () => {
      whatsappWebSessionAPI.connect(7);
      expect(axiosMock.post).toHaveBeenCalledWith(
        '/api/v1/accounts/1/inboxes/7/whatsapp_web_session'
      );
    });

    it('#disconnect unlinks the session', () => {
      whatsappWebSessionAPI.disconnect(7);
      expect(axiosMock.delete).toHaveBeenCalledWith(
        '/api/v1/accounts/1/inboxes/7/whatsapp_web_session'
      );
    });
  });
});
