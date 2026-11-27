require 'rails_helper'

RSpec.describe InboxBotStatus do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  describe '#active_bot?' do
    it 'is false without any bot' do
      expect(inbox.active_bot?).to be false
    end

    it 'is true when a Captain assistant answers the inbox' do
      account.enable_features!('captain_integration')
      create(:captain_inbox, inbox: inbox, captain_assistant: create(:captain_assistant, account: account))

      expect(inbox.reload.active_bot?).to be true
    end

    it 'is false when the account has Captain switched off' do
      create(:captain_inbox, inbox: inbox, captain_assistant: create(:captain_assistant, account: account))

      expect(inbox.reload.active_bot?).to be false
    end
  end

  it 'starts new conversations pending when Captain answers the inbox' do
    account.enable_features!('captain_integration')
    create(:captain_inbox, inbox: inbox, captain_assistant: create(:captain_assistant, account: account))

    expect(create(:conversation, account: account, inbox: inbox.reload)).to be_pending
  end
end
