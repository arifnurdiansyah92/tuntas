module Llm::FeatureRouter
  class UnknownFeatureError < StandardError; end

  CAPTAIN_V2_ASSISTANT_MODEL = 'gpt-5.2'.freeze

  class << self
    def resolve(feature:, account: nil)
      feature_key = feature_key!(feature)
      account_model = account_model_override(account, feature_key)
      return route(feature_key, account_model, :account_override) if account_model.present?

      resolve_default(feature: feature_key, account: account)
    end

    # The route a feature takes when the account has no override of its own: the installation setting
    # (where one applies) or the built-in default.
    def resolve_default(feature:, account: nil)
      feature_key = feature_key!(feature)
      installation_model = installation_model_override(feature_key)
      return route(feature_key, installation_model, :installation_override) if installation_model.present?

      route(feature_key, captain_v2_assistant_model(account, feature_key) || Llm::Models.default_model_for(feature_key), :default)
    end

    # Like resolve, but the installation model (CAPTAIN_OPEN_AI_MODEL) replaces the built-in default; an
    # account override and the Captain V2 assistant default still come first.
    def model_with_installation_default(feature:, account: nil)
      route = resolve(feature: feature, account: account)
      return route[:model] unless route[:source] == :default && captain_v2_assistant_model(account, route[:feature]).nil?

      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_MODEL')&.value.presence || route[:model]
    end

    private

    def feature_key!(feature)
      feature_key = feature.to_s
      raise UnknownFeatureError, "Unknown LLM feature: #{feature_key}" unless Llm::Models.feature?(feature_key)

      feature_key
    end

    def route(feature_key, model, source)
      { feature: feature_key, provider: provider_for(model, source), model: model, source: source }
    end

    def account_model_override(account, feature_key)
      model = account&.captain_models&.[](feature_key).presence
      return unless model
      return model if Llm::Models.valid_model_for?(feature_key, model)
    end

    def installation_model_override(feature_key)
      return unless feature_key == 'conversation_completion'
      return unless TuntasApp.self_hosted_enterprise?

      InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_MODEL')&.value.presence
    end

    def provider_for(model, source)
      Llm::Models.provider_for(model) || ('openai' if source == :installation_override)
    end

    def captain_v2_assistant_model(account, feature_key)
      return unless feature_key == 'assistant'
      return unless account&.feature_enabled?('captain_integration_v2')

      CAPTAIN_V2_ASSISTANT_MODEL
    end
  end
end
