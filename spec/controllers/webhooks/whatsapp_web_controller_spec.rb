require 'rails_helper'

RSpec.describe 'Webhooks::WhatsappWebController', type: :request do
  around { |example| with_modified_env(WHATSAPP_WEB_GATEWAY_SECRET: 'test-secret') { example.run } }

  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_web', provider_config: {}, message_templates: []) }
  let(:session_id) { channel.provider_config['session_id'] }
  let(:body) { { event: 'session', session_id: session_id, data: { id: session_id, status: 'connected' } }.to_json }
  let(:timestamp) { Time.current.to_i.to_s }

  def signature(raw, at: timestamp, secret: 'test-secret')
    "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "#{at}.#{raw}")}"
  end

  def post_event(path, raw, headers)
    post path, params: raw, headers: { 'CONTENT_TYPE' => 'application/json' }.merge(headers)
  end

  it 'queues a signed event for the inbox that owns the session' do
    expect do
      post_event("/webhooks/whatsapp_web/#{session_id}", body,
                 'X-Tuntas-Timestamp' => timestamp, 'X-Tuntas-Signature' => signature(body))
    end.to have_enqueued_job(Webhooks::WhatsappWebEventsJob).with(channel.id, hash_including('event' => 'session'))

    expect(response).to have_http_status(:ok)
  end

  it 'rejects an event signed with another secret' do
    expect do
      post_event("/webhooks/whatsapp_web/#{session_id}", body,
                 'X-Tuntas-Timestamp' => timestamp, 'X-Tuntas-Signature' => signature(body, secret: 'other'))
    end.not_to have_enqueued_job(Webhooks::WhatsappWebEventsJob)

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects an unsigned event' do
    post_event("/webhooks/whatsapp_web/#{session_id}", body, {})

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a replayed event older than five minutes' do
    old = 10.minutes.ago.to_i.to_s
    post_event("/webhooks/whatsapp_web/#{session_id}", body, 'X-Tuntas-Timestamp' => old, 'X-Tuntas-Signature' => signature(body, at: old))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a signed event replayed to another session' do
    other = { event: 'session', session_id: 'another-session', data: { id: 'another-session', status: 'connected' } }.to_json

    expect do
      post_event("/webhooks/whatsapp_web/#{session_id}", other, 'X-Tuntas-Timestamp' => timestamp, 'X-Tuntas-Signature' => signature(other))
    end.not_to have_enqueued_job(Webhooks::WhatsappWebEventsJob)

    expect(response).to have_http_status(:unauthorized)
  end

  it 'answers not found for a session no inbox owns, so the gateway drops it' do
    orphan = { event: 'session', session_id: 'unknown-session', data: { id: 'unknown-session', status: 'connected' } }.to_json
    post_event('/webhooks/whatsapp_web/unknown-session', orphan, 'X-Tuntas-Timestamp' => timestamp, 'X-Tuntas-Signature' => signature(orphan))

    expect(response).to have_http_status(:not_found)
  end
end
