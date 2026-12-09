require 'rails_helper'

RSpec.describe 'WhatsApp QR session API', type: :request do
  around { |example| with_modified_env(WHATSAPP_WEB_GATEWAY_SECRET: 'test-secret') { example.run } }

  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_web', provider_config: {}, message_templates: [],
                              phone_number: '+6285000000001')
  end
  let(:inbox) { channel.inbox }
  let(:session_id) { channel.provider_config['session_id'] }
  let(:session_url) { "http://wa-gateway:8090/sessions/#{session_id}" }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/whatsapp_web_session" }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:pairing) do
    { 'id' => session_id, 'status' => 'pairing', 'qr' => '2@abc', 'qr_expires_at' => 1_765_260_060_000,
      'phone' => nil, 'push_name' => nil, 'error' => nil }
  end
  let(:json_headers) { { 'Content-Type' => 'application/json' } }

  it 'shows an admin the live connection status' do
    stub_request(:get, session_url).to_return(status: 200, body: pairing.to_json, headers: json_headers)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq(pairing)
  end

  it 'starts pairing only for the number of the inbox' do
    request = stub_request(:post, "#{session_url}/connect").with(body: { expected_phone: '6285000000001' })
                                                           .to_return(status: 200, body: pairing.to_json, headers: json_headers)

    post url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(request).to have_been_requested
  end

  it 'unlinks WhatsApp from the inbox' do
    not_paired = pairing.merge('status' => 'not_paired', 'qr' => nil, 'qr_expires_at' => nil)
    request = stub_request(:post, "#{session_url}/logout").to_return(status: 200, body: not_paired.to_json, headers: json_headers)

    delete url, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['status']).to eq('not_paired')
    expect(request).to have_been_requested
  end

  it 'keeps agents out' do
    get url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'answers not found for inboxes that are not WhatsApp QR inboxes' do
    other_inbox = create(:inbox, account: account)

    get "/api/v1/accounts/#{account.id}/inboxes/#{other_inbox.id}/whatsapp_web_session", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end

  it 'reports the gateway as unavailable when it does not answer' do
    stub_request(:get, session_url).to_raise(Errno::ECONNREFUSED)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:service_unavailable)
    expect(response.parsed_body).to eq('error' => 'gateway_unavailable')
  end

  it 'tells the dashboard when the inbox needs a new QR scan' do
    channel.prompt_reauthorization!

    get "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['reauthorization_required']).to be(true)
  end
end
