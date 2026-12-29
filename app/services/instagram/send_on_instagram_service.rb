class Instagram::SendOnInstagramService < Instagram::BaseSendService
  # Temporary errors (the message may have gone out anyway), rate limits, a closed reply window, a missing
  # permission or an expired token: sending the links as text would fail too, or reach the customer twice.
  FINAL_ERROR_CODES = [1, 2, 4, 10, 190, 200, 613].freeze

  private

  def channel_class
    Channel::Instagram
  end

  def send_content
    reply = Instagram::LinkReply.new(message.outgoing_content)
    *leading_texts, last_text = reply.texts
    return unless leading_texts.all? { |text| send_message(text_params(text)) }
    return send_message(text_params(last_text)) if reply.buttons.empty?

    send_buttons(last_text, reply.buttons) { reply.texts_with_links.all? { |text| send_message(text_params(text)) } }
  end

  # Yields when Instagram refuses the buttons themselves, so the links can go out as text instead.
  def send_buttons(text, buttons)
    params = reply_params(attachment: { type: 'template', payload: { template_type: 'button', text: text, buttons: buttons } })
    response = post_message(params)
    return process_response(response, params) unless buttons_refused?(response)

    Rails.logger.warn("Instagram refused link buttons for message #{message.id}: #{response.body}")
    yield
  end

  def buttons_refused?(response)
    error = response.parsed_response['error']
    error.present? && FINAL_ERROR_CODES.exclude?(error['code'])
  end

  def text_params(text)
    reply_params(text: text)
  end

  def reply_params(content)
    merge_human_agent_tag(recipient: { id: contact.get_source_id(inbox.id) }, message: content)
  end

  # Deliver a message with the given payload.
  # https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/messaging-api
  def send_message(message_content)
    process_response(post_message(message_content), message_content)
  end

  # JSON, because form encoding turns the button list into something Meta cannot read.
  def post_message(message_content)
    HTTParty.post(
      "#{Instagram::GraphApi.base_url}/#{channel.instagram_id.presence || 'me'}/messages",
      headers: { 'Content-Type' => 'application/json' },
      body: message_content.to_json,
      query: { access_token: channel.access_token }
    )
  end

  def process_response(response, message_content)
    super.tap { |sent| Instagram::MessageId.remember_sent(sent['message_id']) if sent && sent['message_id'] }
  end

  def merge_human_agent_tag(params)
    global_config = GlobalConfig.get('ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT')

    return params unless global_config['ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT']

    params[:messaging_type] = 'MESSAGE_TAG'
    params[:tag] = 'HUMAN_AGENT'
    params
  end
end
