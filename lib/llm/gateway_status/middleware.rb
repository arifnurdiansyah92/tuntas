# Skips a gateway that is marked down, and records the outcome of each request it sends: an answer clears the mark, a
# connection failure, timeout or server error sets it. It sits outside RubyLLM's retry middleware, so it sees the
# result after the retries.
class Llm::GatewayStatus::Middleware < Faraday::Middleware
  DOWN_ERRORS = [
    Faraday::ConnectionFailed, Faraday::TimeoutError, Errno::ETIMEDOUT, Timeout::Error,
    RubyLLM::ServerError, RubyLLM::ServiceUnavailableError, RubyLLM::OverloadedError
  ].freeze

  def call(env)
    raise Llm::GatewayStatus::Unavailable, "#{env.url.host} failed moments ago" if Llm::GatewayStatus.down?(env.url)

    send_request(env)
  end

  private

  def send_request(env)
    response = @app.call(env)
    Llm::GatewayStatus.mark_up(env.url)
    response
  rescue *DOWN_ERRORS => e
    Llm::GatewayStatus.mark_down(env.url, retry_after: retry_after(e))
    raise
  end

  def retry_after(error)
    response = error.respond_to?(:response) ? error.response : nil
    headers = response.respond_to?(:response_headers) ? response.response_headers : response.try(:headers)
    headers&.[]('Retry-After')
  end
end
