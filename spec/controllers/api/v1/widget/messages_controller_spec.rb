require 'rails_helper'

RSpec.describe '/api/v1/widget/messages', type: :request do
  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:contact) { create(:contact, account: account, email: nil) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: web_widget.inbox) }
  let(:conversation) { create(:conversation, contact: contact, account: account, inbox: web_widget.inbox, contact_inbox: contact_inbox) }
  let(:payload) { { source_id: contact_inbox.source_id, inbox_id: web_widget.inbox.id } }
  let(:token) { Widget::TokenService.new(payload: payload).generate_token }

  before do |example|
    2.times.each { create(:message, account: account, inbox: web_widget.inbox, conversation: conversation) } unless example.metadata[:skip_before]
  end

  describe 'GET /api/v1/widget/messages' do
    context 'when get request is made' do
      it 'returns messages in conversation' do
        get api_v1_widget_messages_url,
            params: { website_token: web_widget.website_token },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        # 2 messages created + 2 messages by the email hook
        expect(json_response['payload'].length).to eq(4)
        expect(json_response['meta']).not_to be_empty
      end

      it 'returns empty messages', :skip_before do
        get api_v1_widget_messages_url,
            params: { website_token: web_widget.website_token },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload'].length).to eq(0)
      end
    end
  end

  describe 'POST /api/v1/widget/messages' do
    context 'when post request is made' do
      it 'creates message in conversation' do
        conversation.destroy! # Test all params
        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])
      end

      it 'creates conversation with custom_attributes when first message is sent' do
        conversation.destroy!
        message_params = { content: 'hello world', timestamp: Time.current }
        custom_attributes = { plan: 'enterprise', source: 'website' }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params, custom_attributes: custom_attributes },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        new_conversation = contact.conversations.last
        expect(new_conversation.custom_attributes).to include('plan' => 'enterprise', 'source' => 'website')
      end

      it 'creates conversation with labels when first message is sent' do
        conversation.destroy!
        label = create(:label, title: 'vip', account: account)
        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params, labels: [label.title] },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        new_conversation = contact.conversations.last
        expect(new_conversation.label_list).to include('vip')
      end

      it 'ignores invalid labels when creating conversation with first message' do
        conversation.destroy!
        create(:label, title: 'valid-label', account: account)
        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params, labels: %w[valid-label nonexistent] },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        new_conversation = contact.conversations.last
        expect(new_conversation.label_list).to include('valid-label')
        expect(new_conversation.label_list).not_to include('nonexistent')
      end

      it 'does not apply labels or custom_attributes when conversation already exists' do
        create(:label, title: 'vip', account: account)
        message_params = { content: 'hello world', timestamp: Time.current }
        custom_attributes = { plan: 'enterprise' }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params,
                       custom_attributes: custom_attributes, labels: ['vip'] },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        conversation.reload
        expect(conversation.custom_attributes).not_to include('plan' => 'enterprise')
        expect(conversation.label_list).not_to include('vip')
      end

      it 'does not create the message' do
        conversation.destroy! # Test all params
        message_params = { content: "#{'h' * 150 * 1000}a", timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)

        json_response = response.parsed_body

        expect(json_response['message']).to eq('Content is too long (maximum is 150000 characters)')
      end

      it 'creates message in conversation with a valid reply to' do
        message_params = { content: 'hello world reply', timestamp: Time.current, reply_to: conversation.messages.first.id }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])
        expect(json_response['content_attributes']['in_reply_to']).to eq(conversation.messages.first.id)
        # check nil for external id since this is a web widget conversation
        expect(json_response['content_attributes']['in_reply_to_external_id']).to be_nil
      end

      it 'creates message in conversation with an in-valid reply to' do
        message_params = { content: 'hello world reply', timestamp: Time.current, reply_to: conversation.messages.first.id + 300 }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])
        expect(json_response['content_attributes']['in_reply_to']).to be_nil
        expect(json_response['content_attributes']['in_reply_to_external_id']).to be_nil
      end

      it 'creates attachment message in conversation' do
        file = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')
        message_params = { content: 'hello world', timestamp: Time.current, attachments: [file] }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token }

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['content']).to eq(message_params[:content])

        expect(conversation.messages.last.attachments.first.file.present?).to be(true)
        expect(conversation.messages.last.attachments.first.file_type).to eq('image')
      end

      it 'does not reopen conversation when conversation is muted' do
        conversation.mute!

        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(response).to have_http_status(:success)
        expect(conversation.reload.resolved?).to be(true)
      end

      it 'does not create resolved activity messages when snoozed conversation is opened' do
        conversation.snoozed!

        message_params = { content: 'hello world', timestamp: Time.current }
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: message_params },
             headers: { 'X-Auth-Token' => token },
             as: :json

        expect(Conversations::ActivityMessageJob).not_to have_been_enqueued.at_least(:once).with(
          conversation,
          {
            account_id: conversation.account_id,
            inbox_id: conversation.inbox_id,
            message_type: :activity,
            content: "Conversation was resolved by #{contact.name}",
            content_attributes: { activity: { type: 'conversation_status_changed', status: 'resolved' } }
          }
        )
        expect(response).to have_http_status(:success)
        expect(conversation.reload.open?).to be(true)
      end
    end
  end

  describe 'visits (a new chat once the visitor comes back)' do
    let(:post_message) do
      lambda do |visit_id|
        headers = { 'X-Auth-Token' => token }
        headers['X-Tuntas-Visit'] = visit_id if visit_id
        post api_v1_widget_messages_url,
             params: { website_token: web_widget.website_token, message: { content: 'halo', timestamp: Time.current } },
             headers: headers,
             as: :json
      end
    end

    it 'continues the open chat within the same visit and records the visit on it' do
      post_message.call('visit-aaaa-1111')
      post_message.call('visit-aaaa-1111')

      expect(contact_inbox.conversations.count).to eq(1)
      expect(conversation.reload.additional_attributes['visit_id']).to eq('visit-aaaa-1111')
      expect(conversation.messages.incoming.where(content: 'halo').count).to eq(2)
    end

    it 'continues an open chat that was active in the last hour, even in a new visit' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, waiting_since: nil, last_activity_at: 45.minutes.ago)

      expect { post_message.call('visit-bbbb-2222') }.not_to change(contact_inbox.conversations, :count)

      expect(conversation.reload).to be_open
      expect(conversation.additional_attributes['visit_id']).to eq('visit-bbbb-2222')
      expect(conversation.messages.incoming.last.content).to eq('halo')
    end

    it 'continues a pending Tuntas AI chat that was active in the last hour, even in a new visit' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, status: :pending,
                           waiting_since: nil, last_activity_at: 45.minutes.ago)

      expect { post_message.call('visit-bbbb-2222') }.not_to change(contact_inbox.conversations, :count)

      expect(conversation.reload.additional_attributes['visit_id']).to eq('visit-bbbb-2222')
      expect(conversation.messages.incoming.last.content).to eq('halo')
    end

    it 'continues a chat waiting for the team to reply in a new visit, however long it was idle' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, waiting_since: 5.hours.ago, last_activity_at: 5.hours.ago)

      expect { post_message.call('visit-bbbb-2222') }.not_to change(contact_inbox.conversations, :count)
      expect(conversation.reload).to be_open
    end

    it 'continues and reopens a snoozed chat waiting for the team to reply in a new visit' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, status: :snoozed,
                           waiting_since: 5.hours.ago, last_activity_at: 5.hours.ago)

      expect { post_message.call('visit-bbbb-2222') }.not_to change(contact_inbox.conversations, :count)
      expect(conversation.reload).to be_open
    end

    it 'starts a new chat in a new visit once a pending Tuntas AI chat was idle for an hour' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, status: :pending,
                           waiting_since: 61.minutes.ago, last_activity_at: 61.minutes.ago)

      expect { post_message.call('visit-bbbb-2222') }.to change(contact_inbox.conversations, :count).by(1)
      expect(conversation.reload).to be_resolved
    end

    context 'when Tuntas AI in the inbox keeps idle chats for three hours' do
      before do
        assistant = create(:captain_assistant, account: account, config: { 'auto_resolve_after' => 180 })
        create(:captain_inbox, inbox: web_widget.inbox, captain_assistant: assistant)
      end

      it 'continues a pending chat idle for two hours in a new visit' do
        conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, status: :pending,
                             waiting_since: nil, last_activity_at: 2.hours.ago)

        expect { post_message.call('visit-bbbb-2222') }.not_to change(contact_inbox.conversations, :count)
        expect(conversation.reload.messages.incoming.last.content).to eq('halo')
      end

      it 'starts a new chat in a new visit once the chat was idle for longer' do
        conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, status: :pending,
                             waiting_since: nil, last_activity_at: 181.minutes.ago)

        expect { post_message.call('visit-bbbb-2222') }.to change(contact_inbox.conversations, :count).by(1)
      end
    end

    it 'starts a new chat in a new visit once the team replied and the chat was idle for an hour, and resolves it' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, waiting_since: nil, last_activity_at: 61.minutes.ago)

      expect { post_message.call('visit-bbbb-2222') }.to change(contact_inbox.conversations, :count).by(1)

      new_chat = contact_inbox.conversations.order(:id).last
      expect(conversation.reload).to be_resolved
      expect(new_chat).to be_open
      expect(new_chat.additional_attributes['visit_id']).to eq('visit-bbbb-2222')
      expect(new_chat.messages.incoming.last.content).to eq('halo')
      expect(response.parsed_body['conversation_id']).to eq(new_chat.display_id)
      expect(Conversations::ActivityMessageJob).to have_been_enqueued.with(
        conversation,
        hash_including(content: "Conversation was resolved because #{contact.name.capitalize} started a new chat")
      )
    end

    it 'sends no CSAT survey for the chat that a new visit closes' do
      web_widget.inbox.update!(csat_survey_enabled: true)
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, waiting_since: nil, last_activity_at: 61.minutes.ago)

      perform_enqueued_jobs(only: EventDispatcherJob) { post_message.call('visit-bbbb-2222') }

      expect(conversation.reload).to be_resolved
      expect(conversation.messages.where(content_type: :input_csat)).to be_empty
    end

    it 'sends the CSAT survey when that chat is later reopened and resolved' do
      web_widget.inbox.update!(csat_survey_enabled: true)
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, waiting_since: nil, last_activity_at: 61.minutes.ago)
      perform_enqueued_jobs(only: EventDispatcherJob) { post_message.call('visit-bbbb-2222') }
      conversation.reload.open!

      expect { perform_enqueued_jobs(only: EventDispatcherJob) { conversation.resolved! } }
        .to change { conversation.messages.where(content_type: :input_csat).count }.from(0).to(1)
    end

    it 'starts a new chat after the previous one was resolved, even in the same visit' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' })
      conversation.resolved!

      expect { post_message.call('visit-aaaa-1111') }.to change(contact_inbox.conversations, :count).by(1)
      expect(conversation.reload).to be_resolved
    end

    it 'keeps an older chat without a recorded visit going' do
      conversation.update!(waiting_since: nil, last_activity_at: 61.minutes.ago)

      expect { post_message.call('visit-bbbb-2222') }.not_to change(contact_inbox.conversations, :count)
      expect(conversation.reload.additional_attributes['visit_id']).to eq('visit-bbbb-2222')
    end

    it 'keeps the open chat when the widget sends no visit' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' })

      expect { post_message.call(nil) }.not_to change(contact_inbox.conversations, :count)
    end

    it 'ignores a malformed visit id' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' })

      expect { post_message.call('bad visit!') }.not_to change(contact_inbox.conversations, :count)
    end

    it 'shows the earlier chats as history' do
      conversation.update!(additional_attributes: { 'visit_id' => 'visit-aaaa-1111' }, waiting_since: nil, last_activity_at: 61.minutes.ago)
      post_message.call('visit-bbbb-2222')

      get api_v1_widget_messages_url,
          params: { website_token: web_widget.website_token },
          headers: { 'X-Auth-Token' => token },
          as: :json

      conversation_ids = response.parsed_body['payload'].pluck('conversation_id').uniq
      expect(conversation_ids).to contain_exactly(conversation.display_id, contact_inbox.conversations.order(:id).last.display_id)
    end
  end

  describe 'PUT /api/v1/widget/messages' do
    context 'when put request targets a message from another visitor in the same inbox' do
      it 'does not update the foreign message' do
        other_contact = create(:contact, account: account, email: nil)
        other_contact_inbox = create(:contact_inbox, contact: other_contact, inbox: web_widget.inbox)
        other_conversation = create(:conversation, contact: other_contact, account: account,
                                                   inbox: web_widget.inbox, contact_inbox: other_contact_inbox)
        foreign_message = create(:message, content_type: 'input_email', account: account,
                                           inbox: web_widget.inbox, conversation: other_conversation)
        original_email = foreign_message.submitted_email

        put api_v1_widget_message_url(foreign_message.id),
            params: { website_token: web_widget.website_token, contact: { email: Faker::Internet.email } },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:not_found)
        expect(foreign_message.reload.submitted_email).to eq(original_email)
      end
    end

    context 'when put request is made with non existing email' do
      it 'updates message in conversation and creates a new contact' do
        message = create(:message, content_type: 'input_email', account: account, inbox: web_widget.inbox, conversation: conversation)
        email = Faker::Internet.email
        contact_params = { email: email }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        message.reload
        expect(message.submitted_email).to eq(email)
        expect(message.conversation.contact.email).to eq(email)
        expect(message.conversation.contact.name).to eq(email.split('@')[0])
      end
    end

    context 'when put request is made with invalid email' do
      it 'rescues the error' do
        message = create(:message, account: account, content_type: 'input_email', inbox: web_widget.inbox, conversation: conversation)
        contact_params = { email: nil }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
      end
    end

    context 'when put request is made with existing email' do
      it 'updates message in conversation and deletes the current contact' do
        message = create(:message, account: account, content_type: 'input_email', inbox: web_widget.inbox, conversation: conversation)
        email = Faker::Internet.email
        existing_contact = create(:contact, account: account, email: email, name: 'John Doe')
        contact_params = { email: email }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        message.reload
        expect(existing_contact.reload.name).to eq('John Doe')
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'ignores the casing of email, updates message in conversation and deletes the current contact' do
        message = create(:message, content_type: 'input_email', account: account, inbox: web_widget.inbox, conversation: conversation)
        email = Faker::Internet.email
        create(:contact, account: account, email: email)
        contact_params = { email: email.upcase }
        put api_v1_widget_message_url(message.id),
            params: { website_token: web_widget.website_token, contact: contact_params },
            headers: { 'X-Auth-Token' => token },
            as: :json

        expect(response).to have_http_status(:success)
        message.reload
        expect { contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end
end
