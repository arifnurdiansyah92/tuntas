require 'rails_helper'

RSpec.describe Channels::Whatsapp::WebSessionTeardownJob do
  around { |example| with_modified_env(WHATSAPP_WEB_GATEWAY_SECRET: 'test-secret') { example.run } }

  it 'unlinks the number and deletes the session on the gateway' do
    request = stub_request(:delete, 'http://wa-gateway:8090/sessions/abc').with(headers: { 'Authorization' => 'Bearer test-secret' })
                                                                          .to_return(status: 204)

    described_class.perform_now('abc')

    expect(request).to have_been_requested
  end
end
