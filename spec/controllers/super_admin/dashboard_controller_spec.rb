require 'rails_helper'

RSpec.describe 'Super Admin dashboard', type: :request do
  let(:super_admin) { create(:super_admin) }

  before { Rails.cache.delete('super_admin:dashboard_stats') }

  it 'counts conversations exactly on a small installation' do
    create_list(:conversation, 3)
    sign_in(super_admin, scope: :super_admin)

    get '/super_admin', as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['conversationsCount']).to eq('3')
  end
end
