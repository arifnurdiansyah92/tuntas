require 'rails_helper'

RSpec.describe Webhooks::WhatsappWebEventsJob do
  around { |example| with_modified_env(WHATSAPP_WEB_GATEWAY_SECRET: 'test-secret') { example.run } }

  after do
    # The dedup lock lives in Redis, which transactional fixtures do not roll back, and every example reuses the
    # contract fixtures' message ids.
    Redis::Alfred.scan_each(match: 'MESSAGE_SOURCE_KEY::*') { |key| Redis::Alfred.delete(key) }
  end

  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_web', provider_config: {}, message_templates: [], phone_number: '+6285000000001')
  end
  let(:inbox) { channel.inbox }
  let(:session_id) { channel.provider_config['session_id'] }

  # The same files the gateway's golden tests produce (services/wa-gateway/testdata/contract).
  def contract(name)
    JSON.parse(Rails.root.join("services/wa-gateway/testdata/contract/#{name}.json").read)
  end

  def source_ids_of(contact)
    inbox.contact_inboxes.where(contact: contact).pluck(:source_id)
  end

  it 'turns an inbound text into a contact with both WhatsApp identities and an incoming message' do
    described_class.perform_now(channel.id, contract('message_text'))

    message = inbox.messages.last
    expect(message).to have_attributes(message_type: 'incoming', content: 'Halo, pesanan saya belum sampai',
                                       source_id: '3EB0A1B2C3D4E5F60718')
    expect(message.sender).to have_attributes(name: 'Budi Santoso', phone_number: '+6281234567890')
    expect(source_ids_of(message.sender)).to contain_exactly('6281234567890', '123456789012345@lid')
  end

  it 'downloads an image from the gateway and links the quoted message' do
    described_class.perform_now(channel.id, contract('message_text'))
    stub_request(:get, "http://wa-gateway:8090/sessions/#{session_id}/media/3EB0F00DFACE00000001")
      .with(headers: { 'Authorization' => 'Bearer test-secret' })
      .to_return(status: 200, body: Rails.root.join('spec/assets/avatar.png').read,
                 headers: { 'Content-Type' => 'image/jpeg', 'Content-Disposition' => 'attachment; filename="3EB0F00DFACE00000001.jpg"' })

    described_class.perform_now(channel.id, contract('message_image'))

    image = inbox.messages.find_by(source_id: '3EB0F00DFACE00000001')
    expect(image.content).to eq('Bukti transfer')
    expect(image.attachments.first.file_type).to eq('image')
    expect(image.content_attributes['in_reply_to']).to eq(inbox.messages.find_by(source_id: '3EB0A1B2C3D4E5F60718').id)
  end

  it 'keeps the message without the file when the media is gone from WhatsApp' do
    stub_request(:get, "http://wa-gateway:8090/sessions/#{session_id}/media/3EB0F00DFACE00000001")
      .to_return(status: 410, body: { error: 'media_gone' }.to_json, headers: { 'Content-Type' => 'application/json' })

    described_class.perform_now(channel.id, contract('message_image'))

    image = inbox.messages.find_by(source_id: '3EB0F00DFACE00000001')
    expect(image.content).to eq('Bukti transfer')
    expect(image.attachments).to be_empty
  end

  it 'fetches the media again on retry when the first download fails for a moment' do
    stub_request(:get, "http://wa-gateway:8090/sessions/#{session_id}/media/3EB0F00DFACE00000001")
      .to_return({ status: 409, body: { error: 'not_connected' }.to_json, headers: { 'Content-Type' => 'application/json' } },
                 { status: 200, body: Rails.root.join('spec/assets/avatar.png').read,
                   headers: { 'Content-Type' => 'image/jpeg', 'Content-Disposition' => 'attachment; filename="3EB0F00DFACE00000001.jpg"' } })

    expect { described_class.perform_now(channel.id, contract('message_image')) }.to raise_error(Down::ClientError)
    described_class.perform_now(channel.id, contract('message_image'))

    expect(inbox.messages.find_by(source_id: '3EB0F00DFACE00000001').attachments.size).to eq(1)
  end

  it 'accepts a customer known only by LID' do
    described_class.perform_now(channel.id, contract('message_lid_only'))

    message = inbox.messages.last
    expect(message.content).to eq('Kak, mau tanya stok')
    expect(message.sender).to have_attributes(name: 'Sari', phone_number: nil)
    expect(source_ids_of(message.sender)).to eq(['987654321098765@lid'])
  end

  it 'records what the business sent from the phone as an outgoing message' do
    described_class.perform_now(channel.id, contract('message_echo_text'))

    message = inbox.messages.last
    expect(message).to have_attributes(message_type: 'outgoing', content: 'Baik kak, kami cek dulu ya', source_id: '3EB0BEEF000000000003')
    expect(message.content_attributes['external_echo']).to be(true)
    expect(source_ids_of(message.conversation.contact)).to include('6281234567890')
  end

  context 'when Tuntas AI answers the inbox' do
    let(:greeting) do
      contract('message_echo_text').tap do |payload|
        payload['data']['message_echoes'][0].merge!('timestamp' => '1765260002',
                                                    'text' => { 'body' => 'Pesan sudah kami terima, admin akan segera membalas.' })
      end
    end

    before do
      inbox.account.enable_features!('captain_integration')
      create(:captain_inbox, inbox: inbox, captain_assistant: create(:captain_assistant, account: inbox.account))
      described_class.perform_now(channel.id, contract('message_text'))
    end

    it 'keeps the chat with Tuntas AI when the phone sends its automatic greeting right after the customer' do
      described_class.perform_now(channel.id, greeting)

      echo = inbox.messages.find_by(source_id: '3EB0BEEF000000000003')
      expect(echo).to have_attributes(message_type: 'outgoing', content: 'Pesan sudah kami terima, admin akan segera membalas.')
      expect(echo.content_attributes).to include('external_echo' => true, 'external_auto_reply' => true,
                                                 'external_created_at' => 1_765_260_002)
      expect(inbox.messages.find_by(source_id: '3EB0A1B2C3D4E5F60718').content_attributes['external_created_at']).to eq(1_765_260_000)
      expect(echo.conversation.reload.status).to eq('pending')
    end

    it 'hands the chat to the team when someone replies from the phone' do
      described_class.perform_now(channel.id, contract('message_echo_text'))

      echo = inbox.messages.find_by(source_id: '3EB0BEEF000000000003')
      expect(echo.content_attributes).not_to have_key('external_auto_reply')
      expect(echo.conversation.reload.status).to eq('open')
    end
  end

  it 'stores a message delivered twice only once' do
    2.times { described_class.perform_now(channel.id, contract('message_text')) }

    expect(inbox.messages.where(source_id: '3EB0A1B2C3D4E5F60718').count).to eq(1)
  end

  it 'marks a sent message as read' do
    conversation = create(:conversation, inbox: inbox, account: inbox.account)
    sent = create(:message, conversation: conversation, message_type: :outgoing, content: 'Sudah dikirim', source_id: '3EB0D00D000000000004')

    described_class.perform_now(channel.id, contract('status_read'))

    expect(sent.reload.status).to eq('read')
  end

  it 'asks admins to reconnect when WhatsApp is unlinked from the phone' do
    expect { described_class.perform_now(channel.id, contract('session_logged_out')) }
      .to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :whatsapp_disconnect)

    expect(channel.reload.reauthorization_required?).to be(true)
  end

  it 'emails the admins only once while the inbox stays unlinked' do
    described_class.perform_now(channel.id, contract('session_logged_out'))

    expect { described_class.perform_now(channel.id, contract('session_logged_out')) }
      .not_to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :whatsapp_disconnect)
  end

  it 'clears the reconnect prompt once WhatsApp is connected again' do
    channel.prompt_reauthorization!

    described_class.perform_now(channel.id, contract('session_connected'))

    expect(channel.reload.reauthorization_required?).to be(false)
  end

  it 'hands an inbound message to Tuntas AI when an assistant answers the inbox' do
    inbox.account.enable_features!('captain_integration')
    create(:captain_inbox, inbox: inbox, captain_assistant: create(:captain_assistant, account: inbox.account))

    expect { described_class.perform_now(channel.id, contract('message_text')) }
      .to have_enqueued_job(Captain::Conversation::ResponseBuilderJob)

    expect(inbox.conversations.last.status).to eq('pending')
  end
end
