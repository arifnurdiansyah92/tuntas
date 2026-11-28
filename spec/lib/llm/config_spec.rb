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
