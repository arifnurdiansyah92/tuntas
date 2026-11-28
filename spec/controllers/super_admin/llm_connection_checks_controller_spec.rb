require 'rails_helper'

RSpec.describe 'Super Admin LLM connection check', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:params) { { api_key: 'sk-test', endpoint: 'https://llm.example.id' } }
  let(:models_url) { 'https://llm.example.id/v1/models' }

  it 'requires a signed-in super admin' do
    post '/super_admin/llm_connection_check', params: params, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(a_request(:get, models_url)).not_to have_been_made
  end

  context 'when a super admin is signed in' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'returns the models of the typed endpoint without saving anything' do
      stub_request(:get, models_url)
        .with(headers: { 'Authorization' => 'Bearer sk-test' })
        .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { data: [{ id: 'llama3.1' }] }.to_json)

      post '/super_admin/llm_connection_check', params: params, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('ok' => true, 'api_base' => 'https://llm.example.id/v1', 'models' => ['llama3.1'])
      expect(InstallationConfig.where(name: %w[CAPTAIN_OPEN_AI_API_KEY CAPTAIN_OPEN_AI_ENDPOINT])).to be_empty
    end

    it 'returns the reason when the check fails' do
      stub_request(:get, models_url).to_return(status: 401, body: '')

      post '/super_admin/llm_connection_check', params: params, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('ok' => false, 'error' => 'The endpoint rejected the API key (HTTP 401).')
    end
  end
end
