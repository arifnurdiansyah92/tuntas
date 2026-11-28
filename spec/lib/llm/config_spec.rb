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
  end
end
