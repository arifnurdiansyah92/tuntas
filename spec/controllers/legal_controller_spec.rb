require 'rails_helper'

RSpec.describe 'Legal pages', type: :request do
  before do
    create(:installation_config, name: 'LEGAL_ENTITY_NAME', value: 'PT Contoh')
    create(:installation_config, name: 'LEGAL_CONTACT_EMAIL', value: 'privasi@example.com')
    GlobalConfig.clear_cache
  end

  after { GlobalConfig.clear_cache }

  { '/privacy-policy' => ['Kebijakan Privasi', 'Privacy Policy'],
    '/terms-of-service' => ['Syarat Layanan', 'Terms of Service'],
    '/data-deletion' => ['Penghapusan Data', 'Data Deletion'] }.each do |path, (indonesian, english)|
    it "serves #{path} without login in Indonesian and English" do
      get path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("<h1>#{indonesian}</h1>", 'privasi@example.com')

      get path, params: { locale: 'en' }
      expect(response.body).to include("<h1>#{english}</h1>", 'privasi@example.com')
    end
  end
end
