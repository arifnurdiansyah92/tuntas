require 'rails_helper'

# While the AI gateway is down, Tuntas AI hands new chats to the team at once instead of making every customer wait
# for another failed call. Every LLM request through RubyLLM reports how the gateway answered.
RSpec.describe Llm::GatewayStatus do
  let(:api_base) { 'https://llm.example.id/v1' }
  let(:completions_url) { 'https://llm.example.id/v1/chat/completions' }
  let(:completion) do
    { id: 'chatcmpl-1', object: 'chat.completion', model: 'cc/claude-sonnet-5-5',
      choices: [{ index: 0, message: { role: 'assistant', content: 'Halo Kak!' }, finish_reason: 'stop' }],
      usage: { prompt_tokens: 12, completion_tokens: 3, total_tokens: 15 } }
  end

  before do
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'gateway-key')
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.id')
  end

  after { Llm::Config.reset! }

  def unavailable(retry_after: nil)
    headers = { 'Content-Type' => 'application/json' }
    headers['Retry-After'] = retry_after.to_s if retry_after
    { status: 503, headers: headers, body: { error: { message: 'OAuth access token has been revoked.' } }.to_json }
  end

  def answered
    { status: 200, headers: { 'Content-Type' => 'application/json' }, body: completion.to_json }
  end

  def ask_gateway
    Llm::Config.chat(model: 'cc/claude-sonnet-5-5').ask('Halo')
  rescue RubyLLM::Error, Faraday::Error
    nil
  end

  it 'counts the gateway up while nothing has failed' do
    expect(described_class.down?(api_base)).to be(false)
  end

  it 'counts the gateway down for as long as its Retry-After asks' do
    stub_request(:post, completions_url).to_return(unavailable(retry_after: 114))

    ask_gateway

    expect(described_class.down?(api_base)).to be(true)
    travel 113.seconds
    expect(described_class.down?(api_base)).to be(true)
    travel 2.seconds
    expect(described_class.down?(api_base)).to be(false)
  end

  it 'tries the gateway again after five minutes at most, whatever it asks' do
    stub_request(:post, completions_url).to_return(unavailable(retry_after: 3600))

    ask_gateway
    travel 301.seconds

    expect(described_class.down?(api_base)).to be(false)
  end

  it 'counts a gateway that cannot be reached as down for a minute' do
    stub_request(:post, completions_url).to_raise(Errno::ECONNREFUSED)

    ask_gateway

    travel 59.seconds
    expect(described_class.down?(api_base)).to be(true)
    travel 2.seconds
    expect(described_class.down?(api_base)).to be(false)
  end

  it 'rests a gateway for half a minute even when it asks for less' do
    described_class.mark_down(completions_url, retry_after: 5)

    travel 29.seconds

    expect(described_class.down?(api_base)).to be(true)
  end

  it 'counts a gateway that times out as down' do
    stub_request(:post, completions_url).to_timeout

    ask_gateway

    expect(described_class.down?(api_base)).to be(true)
  end

  it 'keeps the gateway up when it refuses one request as invalid' do
    stub_request(:post, completions_url).to_return(
      status: 400, headers: { 'Content-Type' => 'application/json' }, body: { error: { message: 'Invalid request' } }.to_json
    )

    ask_gateway

    expect(described_class.down?(api_base)).to be(false)
  end

  # Asking a gateway that has just failed only makes the customer wait for another failure; the caller's fallback
  # (Tuntas AI hands the chat to the team) runs at once instead.
  it 'fails at once while the gateway is down, without asking it' do
    stub_request(:post, completions_url).to_return(unavailable(retry_after: 114), answered)
    ask_gateway

    expect { Llm::Config.chat(model: 'cc/claude-sonnet-5-5').ask('Halo') }.to raise_error(Llm::GatewayStatus::Unavailable)
    expect(a_request(:post, completions_url)).to have_been_made.once
  end

  it 'asks the gateway again once its rest is over' do
    stub_request(:post, completions_url).to_return(unavailable(retry_after: 114), answered)
    ask_gateway

    travel 115.seconds

    expect(Llm::Config.chat(model: 'cc/claude-sonnet-5-5').ask('Halo').content).to eq('Halo Kak!')
  end

  it 'counts the gateway up again when an answer arrives after another request failed' do
    stub_request(:post, completions_url).to_return do
      described_class.mark_down(completions_url, retry_after: 114) # a concurrent request fails meanwhile
      answered
    end

    ask_gateway

    expect(described_class.down?(api_base)).to be(false)
  end

  it 'keeps the state of each endpoint apart' do
    stub_request(:post, completions_url).to_return(unavailable(retry_after: 114))

    ask_gateway

    expect(described_class.down?('https://other-gateway.example.id/v1')).to be(false)
  end

  # A reply job that raised here would leave the customer with no reply and no handoff.
  it 'treats an endpoint it cannot parse as up' do
    expect(described_class.down?('http://llm example')).to be(false)
  end

  it "uses OpenAI's own endpoint when none is configured" do
    InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT').destroy!
    stub_request(:post, 'https://api.openai.com/v1/chat/completions').to_return(unavailable(retry_after: 114))

    ask_gateway

    expect(described_class.down?(nil)).to be(true)
  end
end
