require 'rails_helper'

RSpec.describe Llm::Config do
  after { described_class.reset! }

  describe '.openai_api_base' do
    it 'is nil without a configured endpoint' do
      expect(described_class.openai_api_base).to be_nil
    end

    it 'appends the /v1 API path to the endpoint root' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.id/')

      expect(described_class.openai_api_base).to eq('https://llm.example.id/v1')
    end

    it 'keeps an endpoint that already ends in /v1' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.id/v1')

      expect(described_class.openai_api_base).to eq('https://llm.example.id/v1')
    end
  end

  describe '.api_base_for' do
    it 'applies the same /v1 rule to an endpoint that is not saved' do
      expect(described_class.api_base_for(' http://localhost:11434/ ')).to eq('http://localhost:11434/v1')
      expect(described_class.api_base_for('https://openrouter.ai/api/v1')).to eq('https://openrouter.ai/api/v1')
      expect(described_class.api_base_for('')).to be_nil
    end
  end

  describe '.registry_options' do
    it 'leaves models the registry knows under OpenAI to RubyLLM' do
      expect(described_class.registry_options('gpt-4.1')).to eq({})
      expect(described_class.registry_options(nil)).to eq({})
    end

    it 'sends a gateway model name to the OpenAI-compatible endpoint as it is' do
      expect(described_class.registry_options('cc/claude-sonnet-5-5')).to eq(provider: :openai, assume_model_exists: true)
    end
  end

  describe '.chat and .embed' do
    before { create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'test-key') }

    it 'builds a chat for a model name the registry does not know' do
      chat = described_class.chat(model: 'cc/claude-sonnet-5-5')

      expect(chat.model.id).to eq('cc/claude-sonnet-5-5')
      expect(chat.model.provider).to eq('openai')
    end

    it 'passes the same options to embeddings' do
      allow(RubyLLM).to receive(:embed)

      described_class.embed('halo', model: 'gateway-embed')

      expect(RubyLLM).to have_received(:embed).with('halo', model: 'gateway-embed', provider: :openai, assume_model_exists: true)
    end
  end

  describe '.initialize!' do
    it 're-applies the credentials when they change' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'first-key')
      described_class.initialize!
      expect(RubyLLM.config.openai_api_key).to eq('first-key')

      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY').update!(value: 'second-key')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.id')
      described_class.initialize!

      expect(RubyLLM.config.openai_api_key).to eq('second-key')
      expect(RubyLLM.config.openai_api_base).to eq('https://llm.example.id/v1')
    end

    # The Agents SDK copies only the settings it holds into RubyLLM, so a removed endpoint lived on there and every
    # AI call kept going to the old gateway until a restart.
    it 'stops using an endpoint that was removed' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'gateway-key')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.id')
      described_class.initialize!

      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT').destroy!
      described_class.initialize!

      expect(RubyLLM.config.openai_api_base).to be_nil
    end
  end

  describe 'instructions' do
    let(:completion) do
      { id: 'chatcmpl-1', object: 'chat.completion', model: 'cc/claude-sonnet-5-5',
        choices: [{ index: 0, message: { role: 'assistant', content: 'Halo Kak!' }, finish_reason: 'stop' }],
        usage: { prompt_tokens: 12, completion_tokens: 3, total_tokens: 15 } }
    end

    # Gateways such as 9router drop OpenAI's newer "developer" role without an error, so the model would answer
    # without the assistant's instructions.
    it 'sends them to the endpoint with the system role' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'gateway-key')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.id')
      roles = []
      stub_request(:post, 'https://llm.example.id/v1/chat/completions')
        .with { |request| roles.concat(JSON.parse(request.body)['messages'].pluck('role')) }
        .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: completion.to_json)

      described_class.chat(model: 'cc/claude-sonnet-5-5').with_instructions('Kamu adalah Sena.').ask('Halo')

      expect(roles).to eq(%w[system user])
    end
  end

  describe 'an unavailable gateway' do
    # A gateway whose upstream login had lapsed answered 503 with "Retry-After: 114"; RubyLLM's retry slept that long
    # on each retry, so the reply hung for minutes before Tuntas AI could hand the chat to a human.
    it 'fails at once instead of waiting out a long Retry-After' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'gateway-key')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.id')
      stub_request(:post, 'https://llm.example.id/v1/chat/completions').to_return(
        status: 503, headers: { 'Content-Type' => 'application/json', 'Retry-After' => '114' },
        body: { error: { message: 'OAuth access token has been revoked.' } }.to_json
      )
      still_waiting = Class.new(StandardError)

      expect do
        Timeout.timeout(10, still_waiting) { described_class.chat(model: 'cc/claude-sonnet-5-5').ask('Halo') }
      end.to raise_error(RubyLLM::Error)
      expect(a_request(:post, 'https://llm.example.id/v1/chat/completions')).to have_been_made.once
    end
  end

  describe 'an unreachable gateway' do
    # RubyLLM's one 300-second timeout also bounded connecting, so a gateway whose server was off held each AI reply
    # for minutes before Tuntas AI could hand the chat to the team.
    it 'is given up on after five seconds of trying to connect' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'gateway-key')
      described_class.initialize!

      connection = RubyLLM::Providers::OpenAI.new(RubyLLM.config).connection.connection

      expect(connection.options.open_timeout).to eq(5)
    end
  end

  describe '.with_api_key' do
    # AI tasks (summaries, reply suggestions, the auto-resolve check) reach the model through a per-call context; a
    # gateway's own model name failed there with "Unknown model", so every one of them fell back or handed off.
    it 'reaches a gateway model name the registry does not know' do
      completion = { id: 'chatcmpl-2', object: 'chat.completion', model: 'cc/claude-sonnet-5-5',
                     choices: [{ index: 0, message: { role: 'assistant', content: 'Selesai.' }, finish_reason: 'stop' }],
                     usage: { prompt_tokens: 9, completion_tokens: 2, total_tokens: 11 } }
      stub_request(:post, 'https://llm.example.id/v1/chat/completions')
        .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: completion.to_json)

      reply = described_class.with_api_key('task-key', api_base: 'https://llm.example.id/v1') do |context|
        context.chat(model: 'cc/claude-sonnet-5-5').ask('Apakah percakapan ini selesai?')
      end

      expect(reply.content).to eq('Selesai.')
    end
  end
end
