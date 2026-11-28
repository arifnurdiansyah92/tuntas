require 'rails_helper'

RSpec.describe 'Super Admin Application Config API', type: :request do
  let(:super_admin) { create(:super_admin) }

  describe 'GET /super_admin/app_config' do
    context 'when it is an unauthenticated super admin' do
      it 'returns unauthorized' do
        get '/super_admin/app_config'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated super admin' do
      let!(:config) { create(:installation_config, { name: 'FB_APP_ID', value: 'TESTVALUE' }) }

      it 'shows the app_config page' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/app_config?config=facebook'
        expect(response).to have_http_status(:success)
        expect(response.body).to include(config.value)
      end

      it 'shows the Tuntas AI page with the connection check before the model pickers' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/app_config?config=captain'

        expect(response).to have_http_status(:success)
        page = Nokogiri::HTML(response.body)
        expect(page.at_css('#page-title').text.squish).to eq('Configure Settings - Tuntas AI')
        expect(page.at_css('[data-llm-check]')['data-url']).to eq('/super_admin/llm_connection_check')
        expect(page.css('[data-llm-model-picker] input').pluck('name'))
          .to eq(%w[app_config[CAPTAIN_OPEN_AI_MODEL] app_config[CAPTAIN_EMBEDDING_MODEL]])
        labels = page.css('.field-unit__label label').map { |label| label.text.squish }
        expect(labels.index('API Endpoint (optional)')).to be < labels.index('Model')
        expect(response.body).not_to include('Captain')
      end
    end
  end

  describe 'POST /super_admin/app_config' do
    context 'when it is an unauthenticated super admin' do
      it 'returns unauthorized' do
        post '/super_admin/app_config', params: { app_config: { TESTKEY: 'TESTVALUE' } }
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an aunthenticated super admin' do
      it 'shows the app_config page' do
        sign_in(super_admin, scope: :super_admin)
        post '/super_admin/app_config?config=facebook', params: { app_config: { FB_APP_ID: 'FB_APP_ID' } }

        expect(response).to have_http_status(:found)
        expect(response).to redirect_to(super_admin_settings_path)
        expect(flash[:notice]).to be_present
        expect(flash[:alert]).to be_blank
        expect(flash[:success]).to be_blank

        config = GlobalConfig.get('FB_APP_ID')
        expect(config['FB_APP_ID']).to eq('FB_APP_ID')
      end

      it 'applies Tuntas AI LLM settings without asking for a restart' do
        sign_in(super_admin, scope: :super_admin)
        post '/super_admin/app_config?config=captain', params: { app_config: { CAPTAIN_OPEN_AI_ENDPOINT: 'https://api.openai.com' } }

        expect(response).to have_http_status(:found)
        expect(response).to redirect_to(super_admin_settings_path)
        expect(flash[:notice]).to eq('Tuntas AI settings updated successfully')
        expect(flash[:alert]).to be_blank
        expect(flash[:success]).to be_blank
      end
    end
  end
end
