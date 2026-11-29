# RubyLLM builds its Faraday retry middleware without an upper limit on the wait, so faraday-retry honors whatever
# Retry-After a provider sends. A gateway whose upstream login had lapsed answered 503 with "Retry-After: 114": each of
# the three retries slept almost two minutes, and the customer watched Tuntas AI "typing" for six minutes before the
# chat reached a human. With a cap, a longer Retry-After is not waited for: the call fails at once and the caller's
# fallback (handing the chat to the team) runs. Short waits, and the usual backoff between retries, are unchanged.
module Llm::RetryCap
  MAX_RETRY_WAIT = 10 # seconds

  private

  def setup_retry(faraday)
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
