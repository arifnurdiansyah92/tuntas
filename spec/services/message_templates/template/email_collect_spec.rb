require 'rails_helper'

describe MessageTemplates::Template::EmailCollect do
  context 'when this hook is called' do
    let(:conversation) { create(:conversation) }

    it 'creates the email collect messages' do
      described_class.new(conversation: conversation).perform
      expect(conversation.messages.count).to eq(2)
    end

    it 'creates nothing when another hook run sent the email prompt after the caller checked' do
      create(:message, conversation: conversation, account: conversation.account, message_type: :template, content_type: :input_email)

      expect { described_class.new(conversation: conversation).perform }.not_to(change { conversation.messages.count })
    end

    it 'creates nothing when the conversation was resolved after the caller loaded it' do
      Conversation.find(conversation.id).resolved!

      expect { described_class.new(conversation: conversation).perform }.not_to(change { conversation.messages.count })
    end
  end
end
