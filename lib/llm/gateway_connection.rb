# Tunes the Faraday connection RubyLLM builds for every LLM request, so that a gateway that is down costs a customer
# seconds, not minutes, before Tuntas AI hands the chat to the team:
#
# - RubyLLM sets one timeout (300 s) that also bounds connecting, so a gateway whose server was off held each reply
#   for minutes. Connecting gives up after OPEN_TIMEOUT; reading a long answer keeps RubyLLM's timeout.
# - RubyLLM's retry middleware has no upper limit on the wait, so faraday-retry honors whatever Retry-After a provider
#   sends. A gateway whose upstream login had lapsed answered 503 with "Retry-After: 114": each of the three retries
#   slept almost two minutes, and the customer watched Tuntas AI "typing" for six minutes. With MAX_RETRY_WAIT, a longer
#   Retry-After is not waited for: the call fails at once and the caller's fallback (handing the chat to the team)
#   runs. Short waits, and the usual backoff between retries, are unchanged.
# - Every request reports how the gateway answered to Llm::GatewayStatus, which lets the next chats skip a gateway that
#   has just failed.
module Llm::GatewayConnection
  OPEN_TIMEOUT = 5 # seconds
  MAX_RETRY_WAIT = 10 # seconds

  private

  def setup_timeout(faraday)
    super
    faraday.options.open_timeout = OPEN_TIMEOUT
  end

  def setup_retry(faraday)
    faraday.use Llm::GatewayStatus::Middleware
    faraday.request :retry, {
      max: @config.max_retries,
      interval: @config.retry_interval,
      interval_randomness: @config.retry_interval_randomness,
      backoff_factor: @config.retry_backoff_factor,
      max_interval: MAX_RETRY_WAIT,
      methods: Faraday::Retry::Middleware::IDEMPOTENT_METHODS + [:post],
      exceptions: retry_exceptions
    }
  end
end
