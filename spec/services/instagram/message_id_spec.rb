require 'rails_helper'

describe Instagram::MessageId do
  let(:ids) { JSON.parse(Rails.root.join('spec/fixtures/instagram/unified_login_message_ids.json').read) }

  it 'finds the webhook form of a sent id and the other way round' do
    expect(described_class.aliases(ids['first_send'])).to eq([ids['first_send'], ids['first_echo']])
    expect(described_class.aliases(ids['first_echo'])).to eq([ids['first_echo'], ids['first_send']])
  end

  it 'leaves unknown formats alone' do
    %w[message-id-1 bm90LWFuLWlnLWlk Zx].each { |id| expect(described_class.aliases(id)).to eq([id]) }
  end

  it 'recognises the echo of a remembered message only' do
    described_class.remember_sent(ids['first_send'])

    expect(described_class.sent?(ids['first_echo'])).to be true
    expect(described_class.sent?(ids['second_echo'])).to be false
  end
end
