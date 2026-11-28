require 'rails_helper'

RSpec.describe 'Super Admin support chat widget', type: :request do
  let(:super_admin) { create(:super_admin) }

  before { sign_in(super_admin, scope: :super_admin) }

  # Without a support inbox the widget would request /widget?website_token= and get a 404 on every page.
  it 'is not loaded when no support inbox is configured' do
    get '/super_admin/platform_apps'

    expect(response).to have_http_status(:success)
    expect(response.body).not_to include('tuntasSDK.run')
  end

  it 'loads the configured support inbox' do
    create(:installation_config, name: 'TUNTAS_SUPPORT_WEBSITE_TOKEN', value: 'support-token')
    create(:installation_config, name: 'TUNTAS_SUPPORT_SCRIPT_URL', value: 'https://support.example.id')

    get '/super_admin/platform_apps'

    expect(response.body).to include("websiteToken: 'support-token'", "baseUrl: 'https://support.example.id'")
  end
end
