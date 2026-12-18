# Client for the WhatsApp QR gateway (services/wa-gateway): a whatsmeow service holding one linked-device session per
# Channel::Whatsapp with provider whatsapp_web. Rails calls it on the internal network; the gateway posts signed
# events back to Webhooks::WhatsappWebController. Both sides share WHATSAPP_WEB_GATEWAY_SECRET.
class Whatsapp::WebGateway
  SIGNATURE_TOLERANCE = 5.minutes
  UNAVAILABLE_ERRORS = [
    Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH, Errno::ETIMEDOUT, Errno::EPIPE, EOFError,
    Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, SocketError
  ].freeze

  class Error < StandardError
    attr_reader :code

    def initialize(code, message = code)
      @code = code
      super(message)
    end
  end

  class << self
    def configured?
      secret.present?
    end

    def secret
      ENV.fetch('WHATSAPP_WEB_GATEWAY_SECRET', nil).presence
    end

    def base_url
      ENV.fetch('WHATSAPP_WEB_GATEWAY_URL', nil).presence&.chomp('/') || 'http://wa-gateway:8090'
    end

    def auth_headers
      { 'Authorization' => "Bearer #{secret}" }
    end

    def media_url(session_id, media_id)
      "#{base_url}/sessions/#{session_id}/media/#{ERB::Util.url_encode(media_id)}"
    end

    # The gateway signs "<timestamp>.<raw body>" with HMAC-SHA256; old timestamps are refused so a captured request
    # cannot be replayed.
    def valid_signature?(timestamp:, body:, signature:)
      return false if secret.blank? || timestamp.blank? || signature.blank?
      return false if (Time.current.to_i - timestamp.to_i).abs > SIGNATURE_TOLERANCE

      expected = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "#{timestamp}.#{body}")}"
      ActiveSupport::SecurityUtils.secure_compare(expected, signature)
    end
  end

  def initialize(session_id)
    @session_id = session_id
  end

  def status
    request(:get)
  end

  # Pairing only accepts a phone whose number is expected_phone (digits); the gateway unlinks any other.
  def connect(expected_phone:)
    request(:post, '/connect', json: { expected_phone: expected_phone })
  end

  def logout
    request(:post, '/logout')
  end

  def destroy
    request(:delete)
  end

  # reply_to: { id:, from_me:, text: } of the quoted WhatsApp message. Returns the WhatsApp message id.
  def send_text(to:, text:, reply_to: nil)
    request(:post, '/messages', json: { to: to, text: text, reply_to: reply_to }.compact)['id']
  end

  def send_file(to:, io:, filename:, content_type:, caption: nil)
    file = ActionDispatch::Http::UploadedFile.new(tempfile: io, filename: filename, type: content_type)
    request(:post, '/messages', multipart: { to: to, caption: caption, file: file }.compact, timeout: 120)['id']
  end

  private

  def request(method, path = '', json: nil, multipart: nil, timeout: 15)
    options = { headers: self.class.auth_headers, timeout: timeout }
    if json
      options[:headers] = options[:headers].merge('Content-Type' => 'application/json')
      options[:body] = json.to_json
    elsif multipart
      # httparty streams a body that holds a file, and its streaming writer (0.24) leaves out the blank line after the
      # header of every plain field (to, caption), so the gateway refuses the whole request as an invalid multipart
      # body. The buffered writer is correct; it holds the file in memory, which attachment size limits keep small.
      options[:multipart] = true
      options[:stream_body] = false
      options[:body] = multipart
    end

    response = HTTParty.public_send(method, "#{self.class.base_url}/sessions/#{@session_id}#{path}", options)
    raise Error.new(error_code(response), response.body.to_s) unless response.success?

    response.parsed_response
  rescue *UNAVAILABLE_ERRORS => e
    raise Error.new('gateway_unavailable', e.message)
  end

  def error_code(response)
    parsed = response.parsed_response
    (parsed.is_a?(Hash) && parsed['error'].presence) || "http_#{response.code}"
  end
end
