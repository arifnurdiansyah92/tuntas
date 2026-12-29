require 'rails_helper'

describe Instagram::SendOnInstagramService do
  subject(:send_reply_service) { described_class.new(message: message) }

  let!(:account) { create(:account) }
  let!(:instagram_channel) { create(:channel_instagram, account: account, instagram_id: 'instagram-message-id-123') }
  let!(:instagram_inbox) { create(:inbox, channel: instagram_channel, account: account, greeting_enabled: false) }

  let!(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: instagram_inbox) }
  let(:conversation) { create(:conversation, contact: contact, inbox: instagram_inbox, contact_inbox: contact_inbox) }
  let(:response) { double }
  let(:mock_response) do
    instance_double(
      HTTParty::Response,
      :success? => true,
      :body => { message_id: 'random_message_id' }.to_json,
      :parsed_response => { 'message_id' => 'random_message_id' }
    )
  end

  let(:error_body) do
    {
      'error' => {
        'message' => 'The Instagram account is restricted.',
        'type' => 'OAuthException',
        'code' => 400,
        'fbtrace_id' => 'anyrandomfbtraceid1234567890'
      }
    }
  end

  let(:error_response) do
    instance_double(
      HTTParty::Response,
      :success? => false,
      :body => error_body.to_json,
      :parsed_response => error_body
    )
  end

  let(:response_with_error) do
    instance_double(
      HTTParty::Response,
      :success? => true,
      :body => error_body.to_json,
      :parsed_response => error_body
    )
  end

  describe '#perform' do
    context 'with reply' do
      before do
        allow(HTTParty).to receive(:post).and_return(mock_response)
      end

      context 'without message_tag HUMAN_AGENT' do
        before do
          InstallationConfig.where(name: 'ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT').first_or_create(value: false)
        end

        it 'if message is sent from tuntas and is outgoing' do
          message = create(:message, message_type: 'outgoing', inbox: instagram_inbox, account: account, conversation: conversation)

          response = described_class.new(message: message).perform
          expect(response['message_id']).to eq('random_message_id')
        end

        it 'if message is sent from tuntas and is outgoing with multiple attachments' do
          message = build(:message, content: nil, message_type: 'outgoing', inbox: instagram_inbox, account: account,
                                    conversation: conversation)
          avatar = message.attachments.new(account_id: message.account_id, file_type: :image)
          avatar.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
          sample = message.attachments.new(account_id: message.account_id, file_type: :image)
          sample.file.attach(io: Rails.root.join('spec/assets/sample.png').open, filename: 'sample.png', content_type: 'image/png')
          message.save!

          service = described_class.new(message: message)

          # Stub the send_message method on the service instance
          allow(service).to receive(:send_message)
          service.perform

          # Now you can set expectations on the stubbed method for each attachment
          expect(service).to have_received(:send_message).exactly(:twice)
        end

        it 'if message with attachment is sent from tuntas and is outgoing' do
          message = build(:message, message_type: 'outgoing', inbox: instagram_inbox, account: account, conversation: conversation)
          attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
          attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
          message.save!
          response = described_class.new(message: message).perform

          expect(response['message_id']).to eq('random_message_id')
        end

        it 'if message sent from tuntas is failed' do
          message = create(:message, message_type: 'outgoing', inbox: instagram_inbox, account: account, conversation: conversation)

          allow(HTTParty).to receive(:post).and_return(response_with_error)
          described_class.new(message: message).perform
          expect(HTTParty).to have_received(:post)
          expect(message.reload.status).to eq('failed')
          expect(message.reload.external_error).to eq('400 - The Instagram account is restricted.')
        end
      end

      context 'with message_tag HUMAN_AGENT' do
        before do
          InstallationConfig.where(name: 'ENABLE_MESSENGER_CHANNEL_HUMAN_AGENT').first_or_create(value: true)
        end

        it 'if message is sent from tuntas and is outgoing' do
          message = create(:message, message_type: 'outgoing', inbox: instagram_inbox, account: account, conversation: conversation)

          allow(HTTParty).to receive(:post).with(
            {
              recipient: { id: contact.get_source_id(instagram_inbox.id) },
              message: {
                text: message.content
              },
              messaging_type: 'MESSAGE_TAG',
              tag: 'HUMAN_AGENT'
            }
          ).and_return(
            {
              'message_id': 'random_message_id'
            }
          )

          described_class.new(message: message).perform
          expect(HTTParty).to have_received(:post)
        end
      end

      context 'when the reply has a link' do
        let(:message) do
          create(:message, message_type: 'outgoing', content: "Cek harganya di sini:\nhttps://playfast.id/katalog", inbox: instagram_inbox,
                           account: account, conversation: conversation)
        end
        let(:refused_buttons) do
          error = { 'error' => { 'message' => 'Invalid message data', 'code' => 100 } }
          instance_double(HTTParty::Response, success?: false, body: error.to_json, parsed_response: error)
        end

        let(:sent_messages) { [] }

        def answer_with(*responses)
          allow(HTTParty).to receive(:post) do |_url, options|
            sent_messages << JSON.parse(options[:body])['message']
            responses.many? ? responses.shift : responses.first
          end
        end

        it 'sends the link as a button and keeps the stored message as written' do
          answer_with(mock_response)
          send_reply_service.perform

          expect(sent_messages).to eq(
            [{ 'attachment' => { 'type' => 'template', 'payload' => {
              'template_type' => 'button', 'text' => 'Cek harganya di sini:',
              'buttons' => [{ 'type' => 'web_url', 'url' => 'https://playfast.id/katalog', 'title' => 'playfast.id/katalog' }]
            } } }]
          )
          expect(message.reload).to have_attributes(source_id: 'random_message_id', status: 'sent')
          expect(message.content).to include('https://playfast.id/katalog')
        end

        it 'sends the link as text when Instagram refuses the button' do
          answer_with(refused_buttons, mock_response)
          send_reply_service.perform

          expect(sent_messages.last).to eq('text' => "Cek harganya di sini:\nhttps://playfast.id/katalog")
          expect(message.reload).to have_attributes(source_id: 'random_message_id', status: 'sent')
        end

        it 'marks the message failed when the text is refused too' do
          allow(HTTParty).to receive(:post).and_return(refused_buttons)
          send_reply_service.perform

          expect(message.reload).to have_attributes(status: 'failed', external_error: '100 - Invalid message data')
        end

        it 'does not send again when the reply window is closed' do
          error = { 'error' => { 'message' => 'Outside of allowed window', 'code' => 10 } }
          allow(HTTParty).to receive(:post)
            .and_return(instance_double(HTTParty::Response, success?: false, body: error.to_json, parsed_response: error))
          send_reply_service.perform

          expect(HTTParty).to have_received(:post).once
          expect(message.reload.status).to eq('failed')
        end
      end

      it 'sends text beyond the Instagram limit in parts and remembers every part' do
        responses = %w[part-1 part-2].map do |id|
          instance_double(HTTParty::Response, success?: true, body: '{}', parsed_response: { 'message_id' => id })
        end
        allow(HTTParty).to receive(:post).and_return(*responses)
        message = create(:message, message_type: 'outgoing', content: 'halo ' * 300, inbox: instagram_inbox, account: account,
                                   conversation: conversation)
        described_class.new(message: message).perform

        expect(HTTParty).to have_received(:post).twice
        expect(message.reload.source_id).to eq('part-2')
        expect(Instagram::MessageId.sent?('part-1')).to be true
      end

      context 'when handling errors' do
        it 'handles HTTP errors' do
          message = create(:message, message_type: 'outgoing', inbox: instagram_inbox, account: account, conversation: conversation)
          allow(HTTParty).to receive(:post).and_return(error_response)

          described_class.new(message: message).perform

          expect(message.reload.status).to eq('failed')
          expect(message.reload.external_error).to eq('400 - The Instagram account is restricted.')
        end

        it 'handles response errors' do
          message = create(:message, message_type: 'outgoing', inbox: instagram_inbox, account: account, conversation: conversation)

          error_response = instance_double(
            HTTParty::Response,
            success?: true,
            body: { 'error' => { 'message' => 'Invalid message format', 'code' => 100 } }.to_json,
            parsed_response: { 'error' => { 'message' => 'Invalid message format', 'code' => 100 } }
          )

          allow(HTTParty).to receive(:post).and_return(error_response)

          described_class.new(message: message).perform

          expect(message.reload.status).to eq('failed')
          expect(message.reload.external_error).to eq('100 - Invalid message format')
        end

        it 'handles reauthorization errors if access token is expired' do
          message = create(:message, message_type: 'outgoing', inbox: instagram_inbox, account: account, conversation: conversation)

          error_response = instance_double(
            HTTParty::Response,
            success?: false,
            body: { 'error' => { 'message' => 'Access token has expired', 'code' => 190 } }.to_json,
            parsed_response: { 'error' => { 'message' => 'Access token has expired', 'code' => 190 } }
          )

          allow(HTTParty).to receive(:post).and_return(error_response)

          described_class.new(message: message).perform

          expect(message.reload.status).to eq('failed')
          expect(message.reload.external_error).to eq('190 - Access token has expired')
          expect(instagram_channel.reload).to be_reauthorization_required
        end
      end
    end
  end
end
