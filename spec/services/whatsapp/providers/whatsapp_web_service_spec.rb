require 'rails_helper'

describe Whatsapp::Providers::WhatsappWebService do
  subject(:service) { described_class.new(whatsapp_channel: channel) }

  around { |example| with_modified_env(WHATSAPP_WEB_GATEWAY_SECRET: 'test-secret') { example.run } }

  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_web', provider_config: {}, message_templates: []) }
  let(:session_id) { channel.provider_config['session_id'] }
  let(:messages_url) { "http://wa-gateway:8090/sessions/#{session_id}/messages" }
  let(:conversation) { create(:conversation, inbox: channel.inbox, account: channel.account) }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }

  def gateway_reply(id)
    { status: 200, body: { id: id, timestamp: 1_765_260_300_000 }.to_json, headers: json_headers }
  end

  describe '#send_message' do
    it 'sends the text to the gateway and returns the WhatsApp message id' do
      message = create(:message, message_type: :outgoing, content: 'Halo kak', conversation: conversation)
      request = stub_request(:post, messages_url)
                .with(headers: { 'Authorization' => 'Bearer test-secret' }, body: { to: '6281234567890', text: 'Halo kak' })
                .to_return(gateway_reply('3EB0OUT'))

      expect(service.send_message('6281234567890', message)).to eq('3EB0OUT')
      expect(request).to have_been_requested
    end

    it 'quotes the message the agent replied to' do
      quoted = create(:message, message_type: :incoming, content: 'Pesanan saya mana?', conversation: conversation, source_id: '3EB0IN')
      message = create(:message, message_type: :outgoing, content: 'Sedang dikirim', conversation: conversation,
                                 content_attributes: { in_reply_to: quoted.id })
      request = stub_request(:post, messages_url)
                .with(body: { to: '6281234567890', text: 'Sedang dikirim',
                              reply_to: { id: '3EB0IN', from_me: false, text: 'Pesanan saya mana?' } })
                .to_return(gateway_reply('3EB0OUT'))

      service.send_message('6281234567890', message)

      expect(request).to have_been_requested
    end

    it 'sends the options of a select message as a numbered list' do
      message = create(:message, message_type: :outgoing, content: 'Pilih:', conversation: conversation, content_type: 'input_select',
                                 content_attributes: { items: [{ title: 'Ya', value: 'ya' }, { title: 'Tidak', value: 'tidak' }] })
      request = stub_request(:post, messages_url)
                .with(body: { to: '6281234567890', text: "Pilih:\n\n1. Ya\n2. Tidak" })
                .to_return(gateway_reply('3EB0OUT'))

      service.send_message('6281234567890', message)

      expect(request).to have_been_requested
    end

    it 'uploads an attachment with the text as its caption' do
      message = build(:message, message_type: :outgoing, content: 'Bukti', conversation: conversation)
      message.attachments.new(account_id: channel.account_id, file_type: :image,
                              file: Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png'))
      message.save!
      request = stub_request(:post, messages_url).with do |req|
        req.headers['Content-Type'].start_with?('multipart/form-data') &&
          req.body.include?('name="to"') && req.body.include?('6281234567890') &&
          req.body.include?('name="caption"') && req.body.include?('Bukti') &&
          req.body.include?('filename="avatar.png"')
      end.to_return(gateway_reply('3EB0IMG'))

      expect(service.send_message('6281234567890', message)).to eq('3EB0IMG')
      expect(request).to have_been_requested
    end

    it 'marks the message failed when the chat is outside the 24-hour window' do
      message = create(:message, message_type: :outgoing, content: 'Halo lagi', conversation: conversation)
      stub_request(:post, messages_url)
        .to_return(status: 422, body: { error: 'outside_window', message: 'no inbound message in 24h' }.to_json, headers: json_headers)

      expect(service.send_message('6281234567890', message)).to be_nil
      expect(message.reload).to have_attributes(status: 'failed', external_error: I18n.t('errors.whatsapp_web.outside_window'))
    end

    it 'marks the message failed when the gateway cannot be reached' do
      message = create(:message, message_type: :outgoing, content: 'Halo', conversation: conversation)
      stub_request(:post, messages_url).to_raise(Errno::ECONNREFUSED)

      expect(service.send_message('6281234567890', message)).to be_nil
      expect(message.reload).to have_attributes(status: 'failed', external_error: I18n.t('errors.whatsapp_web.gateway_unavailable'))
    end
  end

  describe '#send_template' do
    it 'fails the message without calling the gateway' do
      message = create(:message, message_type: :outgoing, content: 'template', conversation: conversation)

      expect(service.send_template('6281234567890', { name: 'promo' }, message)).to be_nil
      expect(message.reload).to have_attributes(status: 'failed', external_error: I18n.t('errors.whatsapp_web.templates_unsupported'))
      expect(a_request(:any, /wa-gateway/)).not_to have_been_made
    end
  end

  describe '#media_url' do
    it 'keeps a media id from escaping the session path' do
      expect(service.media_url('../../x')).to eq("http://wa-gateway:8090/sessions/#{session_id}/media/..%2F..%2Fx")
    end
  end
end
