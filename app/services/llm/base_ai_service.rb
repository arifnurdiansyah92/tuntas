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

  def resolve_model(feature, account)
    if feature.blank?
      return InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_MODEL')&.value.presence || LlmConstants::DEFAULT_MODEL
    end

    Llm::FeatureRouter.model_with_installation_default(feature: feature, account: account)
  end

  def sanitize_json_response(content)
    content&.strip&.sub(/\A```(?:json)?\s*/, '')&.sub(/\s*```\z/, '')&.strip
  end
end
