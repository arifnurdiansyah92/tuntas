# Remembers, per LLM endpoint, that the gateway has just failed: it refused or dropped the connection, timed out, or
# answered with a server error. While it is marked down, requests to it fail at once with Unavailable instead of
# making each customer wait for another failed call, and the caller's fallback runs (a Tuntas AI reply hands the chat
# to the team). The mark lasts as long as the gateway's Retry-After asks (bounded to MIN_DOWN_SECONDS..MAX_DOWN_SECONDS,
# DEFAULT_DOWN_SECONDS without one); then the next request tries the gateway again. Every request RubyLLM sends goes
# through Middleware (installed by Llm::GatewayConnection). The super admin connection check does not, so it always
# reaches the gateway.
module Llm::GatewayStatus
  # Not one of Middleware::DOWN_ERRORS, so a skipped request never extends the mark.
  class Unavailable < RubyLLM::Error; end

  KEY = 'LLM_GATEWAY_DOWN::%<endpoint>s'.freeze
  DEFAULT_DOWN_SECONDS = 60
  MIN_DOWN_SECONDS = 30
  MAX_DOWN_SECONDS = 300
  # RubyLLM's own endpoint for the OpenAI provider, used when the installation configures none.
  DEFAULT_API_BASE = 'https://api.openai.com/v1'.freeze

  class << self
    def down?(api_base)
      key = key_for(api_base.presence || DEFAULT_API_BASE)
      key.present? && Redis::Alfred.get(key).to_i > Time.current.to_i
    end

    def mark_down(url, retry_after: nil)
      key = key_for(url)
      return if key.blank?

      seconds = (Integer(retry_after.to_s, exception: false) || DEFAULT_DOWN_SECONDS).clamp(MIN_DOWN_SECONDS, MAX_DOWN_SECONDS)
      Redis::Alfred.set(key, Time.current.to_i + seconds, ex: seconds)
    end

    def mark_up(url)
      key = key_for(url)
      Redis::Alfred.delete(key) if key.present?
    end

    private

    def key_for(url)
      uri = URI.parse(url.to_s)
      return if uri.host.blank?

      format(KEY, endpoint: "#{uri.host}:#{uri.port}")
    rescue URI::InvalidURIError
      nil
    end
  end
end
