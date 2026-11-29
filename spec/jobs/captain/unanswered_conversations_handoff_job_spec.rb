require 'rails_helper'

# The safety net behind Tuntas AI: when a reply never comes (a lost job, a worker restart, a gateway that hangs), the
# customer reaches the team after a short wait instead of waiting for the hourly auto-resolution.
RSpec.describe Captain::UnansweredConversationsHandoffJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:assistant) do
    create(:captain_assistant, account: account, config: { 'handoff_message' => 'Baik, saya teruskan ke tim CS ya.' })
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }

  before { create(:captain_inbox, captain_assistant: assistant, inbox: inbox) }

  # The customer's chat starts with this message, so the conversation is created then too.
  def customer_writes(minutes_ago, inbox_to: nil)
    travel_to(minutes_ago.minutes.ago) do
      chat = inbox_to ? create(:conversation, account: account, inbox: inbox_to, status: :pending) : conversation
      create(:message, conversation: chat, account: account, inbox: chat.inbox, message_type: :incoming, content: 'Pesanan saya belum sampai')
      chat
    end
  end

  def public_replies(to: conversation)
    to.messages.outgoing.where(private: false).pluck(:content)
  end

  it 'hands a customer the AI left unanswered to the team' do
    customer_writes(3)

    described_class.perform_now

    expect(conversation.reload.status).to eq('open')
    expect(public_replies).to eq(['Baik, saya teruskan ke tim CS ya.'])
  end

  it 'leaves the AI time to answer a recent message' do
    customer_writes(0.5)

    described_class.perform_now

    expect(conversation.reload.status).to eq('pending')
    expect(public_replies).to be_empty
  end

  it 'leaves a conversation the AI has answered' do
    customer_writes(5)
    travel_to(4.minutes.ago) do
      create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: assistant,
                       content: 'Boleh minta nomor pesanannya?')
    end

    described_class.perform_now

    expect(conversation.reload.status).to eq('pending')
  end

  it 'leaves inboxes where another bot answers instead of Tuntas AI' do
    create(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot, account: account))
    customer_writes(5)

    described_class.perform_now

    expect(conversation.reload.status).to eq('pending')
  end

  it 'leaves inboxes without Tuntas AI' do
    other_conversation = customer_writes(5, inbox_to: create(:inbox, account: account))

    described_class.perform_now

    expect(other_conversation.reload.status).to eq('pending')
  end

  it 'records the handoff for the Tuntas AI V2 reports' do
    account.enable_features!('captain_integration_v2')
    allow(Captain::ConversationEvents).to receive(:handed_off)
    customer_writes(3)

    described_class.perform_now

    expect(Captain::ConversationEvents).to have_received(:handed_off).with(
      conversation: conversation, assistant: assistant, source: 'reply_timeout', reason_category: :tool_failure, at: kind_of(Time)
    )
  end
end
