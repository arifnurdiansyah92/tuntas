# Lists the models an OpenAI-compatible endpoint offers (GET <api base>/models) for an API key and endpoint
# that may not be saved yet, so a super admin can check the connection and pick models from a list.
class Llm::ModelCatalogService
  TIMEOUT = 10
  CONNECTION_ERRORS = [
    SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError, HTTParty::Error
  ].freeze

  def initialize(api_key:, endpoint:)
    @api_key = api_key.to_s.strip
    @api_base = Llm::Config.api_base_for(endpoint) || "#{LlmConstants::OPENAI_API_ENDPOINT}/v1"
  end

  def perform
    return failure("The endpoint must be an http:// or https:// URL (got #{@api_base}).") unless http_url?

    response = HTTParty.get("#{@api_base}/models", headers: headers, timeout: TIMEOUT)
    return failure(http_error(response)) unless response.success?

    models = model_ids(response.body)
    return failure("#{@api_base}/models answered, but not with an OpenAI-compatible model list.") if models.nil?

    { ok: true, api_base: @api_base, models: models }
  rescue Timeout::Error
    failure("No answer from #{@api_base} within #{TIMEOUT} seconds.")
  rescue *CONNECTION_ERRORS => e
    failure("Could not connect to #{@api_base}: #{e.message}")
  end

  private

  def http_url?
    uri = URI.parse(@api_base)
    uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  def headers
    headers = { 'Accept' => 'application/json' }
    headers['Authorization'] = "Bearer #{@api_key}" if @api_key.present?
    headers
  end

  # OpenAI and most compatible servers answer {"data": [{"id": ...}]}; a few (Together, for one) send a bare array.
  def model_ids(body)
    parsed = JSON.parse(body.to_s)
    entries = parsed.is_a?(Hash) ? parsed['data'] : parsed
    return unless entries.is_a?(Array)

    entries.filter_map { |entry| entry['id'].presence&.to_s if entry.is_a?(Hash) }.uniq.sort
  rescue JSON::ParserError
    nil
  end

  def http_error(response)
    message = case response.code
              when 401, 403 then "The endpoint rejected the API key (HTTP #{response.code})"
              when 404 then "No model list at #{@api_base}/models (HTTP 404). Check the endpoint: /v1 is added unless it already ends with it"
              else "#{@api_base}/models answered HTTP #{response.code}"
              end
    detail = provider_message(response.body)
    detail ? "#{message}: #{detail}" : "#{message}."
  end

  # The error text providers put in the body: {"error": {"message": ...}}, {"error": ...}, {"message": ...} or {"detail": ...}.
  def provider_message(body)
    parsed = JSON.parse(body.to_s)
    return unless parsed.is_a?(Hash)

    error = parsed['error']
    text = error.is_a?(Hash) ? error['message'] : error
    text = parsed['message'] || parsed['detail'] if text.blank?
    text.to_s.squish.truncate(200).presence
  rescue JSON::ParserError
    nil
  end

  def failure(message)
    { ok: false, api_base: @api_base, error: message }
  end
end
