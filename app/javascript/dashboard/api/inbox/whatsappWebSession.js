/* global axios */
import ApiClient from '../ApiClient';

// Pairing session of a WhatsApp (Scan QR) inbox. Every call resolves with the
// gateway's SessionStatus: { id, status, qr, qr_expires_at, phone, push_name, error }.
class WhatsappWebSessionAPI extends ApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  sessionUrl(inboxId) {
    return `${this.url}/${inboxId}/whatsapp_web_session`;
  }

  get(inboxId) {
    return axios.get(this.sessionUrl(inboxId));
  }

  connect(inboxId) {
    return axios.post(this.sessionUrl(inboxId));
  }

  disconnect(inboxId) {
    return axios.delete(this.sessionUrl(inboxId));
  }
}

export default new WhatsappWebSessionAPI();
