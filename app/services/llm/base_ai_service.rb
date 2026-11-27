# Base for services that call the OpenAI-compatible API directly through the ruby-openai client, with the
# installation's Captain credentials and endpoint.
class Llm::BaseAiService
  REQUEST_TIMEOUT = 60

  attr_reader :client, :model

  def initialize(feature: nil, account: nil)
    @client = OpenAI::Client.new(
      access_token: InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value,
      uri_base: Llm::Config.openai_api_base || "#{LlmConstants::OPENAI_API_ENDPOINT}/v1",
      request_timeout: REQUEST_TIMEOUT
    )
    @model = resolve_model(feature, account)
  end

  private

  # The installation model (CAPTAIN_OPEN_AI_MODEL) replaces built-in defaults; account overrides and the
  # Captain V2 assistant default still win over it.
  def resolve_model(feature, account)
    installation_model = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_MODEL')&.value.presence
    return installation_model || LlmConstants::DEFAULT_MODEL if feature.blank?

    route = Llm::FeatureRouter.resolve(feature: feature, account: account)
    builtin_default = route[:source] == :default && !captain_v2_assistant?(feature, account)
    builtin_default && installation_model ? installation_model : route[:model]
  end

  def captain_v2_assistant?(feature, account)
    feature.to_s == 'assistant' && account&.feature_enabled?('captain_integration_v2')
  end

  def sanitize_json_response(content)
    content&.strip&.sub(/\A```(?:json)?\s*/, '')&.sub(/\s*```\z/, '')&.strip
  end
end
