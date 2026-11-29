require 'ruby_llm'

module Llm::Config
  DEFAULT_MODEL = 'gpt-4.1-mini'.freeze

  class << self
    # Applies the installation's Captain credentials (CAPTAIN_OPEN_AI_API_KEY / CAPTAIN_OPEN_AI_ENDPOINT /
    # CAPTAIN_OPEN_AI_MODEL) to RubyLLM and the Agents SDK. Cheap when nothing changed, and re-applied as
    # soon as a super admin edits them, so web and worker processes never need a restart.
    def initialize!
      settings = [system_api_key, openai_api_base, installation_model]
      return if @applied_settings == settings

      configure_ruby_llm(*settings)
      configure_agents(*settings)
      @applied_settings = settings
    end

    def initialized?
      !@applied_settings.nil?
    end

    def reset!
      @applied_settings = nil
    end

    def chat(model: nil, **options)
      initialize!
      RubyLLM.chat(model: model, **registry_options(model).merge(options))
    end

    def embed(text, model: nil, **options)
      initialize!
      RubyLLM.embed(text, model: model, **registry_options(model).merge(options))
    end

    # Tuntas reaches every model through its one OpenAI-compatible endpoint. A model that RubyLLM's registry
    # does not list under OpenAI (a gateway's own name, such as "cc/claude-sonnet-5-5") is sent there as it is,
    # instead of failing with ModelNotFoundError or going to a provider Tuntas has no key for.
    def registry_options(model)
      return {} if model.blank? || openai_model?(model)

      { provider: :openai, assume_model_exists: true }
    end

    def with_api_key(api_key, api_base: nil)
      initialize!
      context = RubyLLM.context do |config|
        config.openai_api_key = api_key
        config.openai_api_base = api_base
      end

      yield GatewayContext.new(context)
    end

    # API base URL for the OpenAI-compatible endpoint. CAPTAIN_OPEN_AI_ENDPOINT is the server root
    # (default https://api.openai.com/), so the /v1 API path is appended unless it is already there.
    # nil when no endpoint is configured (the providers' own default applies).
    def openai_api_base
      api_base_for(InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value)
    end

    # The same rule for an endpoint that is not saved yet (the super admin connection check).
    def api_base_for(endpoint)
      endpoint = endpoint.to_s.strip.chomp('/')
      return if endpoint.blank?

      endpoint.end_with?('/v1') ? endpoint : "#{endpoint}/v1"
    end

    private

    def openai_model?(model)
      RubyLLM.models.find(model.to_s, :openai)
      true
    rescue RubyLLM::ModelNotFoundError
      false
    end

    def configure_ruby_llm(api_key, api_base, _model)
      RubyLLM::Connection.prepend(Llm::GatewayConnection) unless RubyLLM::Connection <= Llm::GatewayConnection
      RubyLLM.configure do |config|
        config.openai_api_key = api_key.presence
        config.openai_api_base = api_base
        # RubyLLM sends instructions with OpenAI's newer "developer" role by default. OpenAI-compatible gateways
        # (9router, for one) drop that role without an error, so every assistant and AI feature would answer without
        # its instructions. All of them, and OpenAI itself, accept the "system" role.
        config.openai_use_system_role = true
        config.model_registry_file = Rails.root.join('config/llm_models.json').to_s
        config.logger = Rails.logger
      end
    end

    def configure_agents(api_key, api_base, model)
      return if api_key.blank?

      Agents.configure do |config|
        config.openai_api_key = api_key
        # Always assigned: Agents copies only the values it holds into RubyLLM, so a removed endpoint would live on.
        config.openai_api_base = api_base.presence
        config.default_model = model.presence || LlmConstants::DEFAULT_MODEL
        config.debug = false
      end
    end

    def system_api_key
      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value
    end

    def installation_model
      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_MODEL')&.value
    end
  end

  # The per-call RubyLLM context .with_api_key yields to AI tasks (summaries, reply suggestions, the auto-resolve
  # check). Its chats send a gateway's own model name to the endpoint the way .chat does.
  class GatewayContext < SimpleDelegator
    def chat(model: nil, **options, &)
      __getobj__.chat(model: model, **Llm::Config.registry_options(model).merge(options), &)
    end
  end
end
