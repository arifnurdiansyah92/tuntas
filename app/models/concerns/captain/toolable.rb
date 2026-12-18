module Captain::Toolable
  extend ActiveSupport::Concern

  def build_request_url(params)
    Liquid::Template.parse(endpoint_url).render(stringify_params(params))
  end

  def build_request_body(params)
    return if request_template.blank?

    Liquid::Template.parse(request_template).render(stringify_params(params))
  end

  def build_auth_headers
    case auth_type
    when 'bearer'
      { 'Authorization' => "Bearer #{auth_config['token']}" }
    when 'api_key'
      { api_key_header_name => auth_config['key'] }
    else
      {}
    end
  end

  def api_key_header_name
    auth_config['name'] || 'X-API-Key'
  end

  def build_basic_auth_credentials
    return unless auth_basic?

    [auth_config['username'], auth_config['password']]
  end

  def format_response(raw_response)
    return raw_response if response_template.blank?

    parsed = begin
      JSON.parse(raw_response)
    rescue JSON::ParserError, TypeError
      raw_response
    end
    Liquid::Template.parse(response_template).render('response' => parsed)
  end

  def build_metadata_headers(state)
    {
      'X-Tuntas-Account-Id' => state[:account_id]&.to_s,
      'X-Tuntas-Assistant-Id' => state[:assistant_id]&.to_s,
      'X-Tuntas-Tool-Slug' => slug,
      'X-Tuntas-Conversation-Id' => state.dig(:conversation, :id)&.to_s,
      'X-Tuntas-Conversation-Display-Id' => state.dig(:conversation, :display_id)&.to_s,
      'X-Tuntas-Contact-Inbox-Id' => state.dig(:contact_inbox, :id)&.to_s,
      'X-Tuntas-Contact-Inbox-Verified' => contact_inbox_verified_header(state),
      'X-Tuntas-Contact-Id' => state.dig(:contact, :id)&.to_s,
      'X-Tuntas-Contact-Email' => state.dig(:contact, :email).presence,
      'X-Tuntas-Contact-Phone' => state.dig(:contact, :phone_number).presence,
      'X-Tuntas-Contact-Identifier' => verified_contact_identifier(state),
      'X-Tuntas-Contact-Whatsapp' => whatsapp_number(state)
    }.compact
  end

  # The customer's WhatsApp number (digits only) as WhatsApp itself reported it: the digits source_id of the contact in
  # this WhatsApp inbox, preferring the one the conversation sits on (the contact also has a "<lid>@lid" identity there).
  # Unlike the contact's phone number, which can be edited, a tool can trust it as the customer's identity.
  def whatsapp_number(state)
    return unless state[:channel_type] == 'Channel::Whatsapp'

    numbers = ContactInbox.where(inbox_id: state.dig(:conversation, :inbox_id), contact_id: state.dig(:conversation, :contact_id))
                          .order(:id).pluck(:id, :source_id).to_h.select { |_id, source_id| source_id.match?(/\A\d+\z/) }
    numbers[state.dig(:contact_inbox, :id)] || numbers.values.first
  end

  # The contact's identifier is what the website signed with the inbox HMAC (setUser). Only send it while that
  # signature holds, so a tool can trust it as the customer's identity; the email and phone can be edited by the
  # visitor without HMAC and must never be used for that.
  def verified_contact_identifier(state)
    return unless state.dig(:contact_inbox, :hmac_verified)

    state.dig(:contact, :identifier).presence
  end

  def contact_inbox_verified_header(state)
    state.dig(:contact_inbox, :hmac_verified) ? 'true' : 'false'
  end

  def to_tool_metadata
    { id: slug, title: title, description: description, custom: true }
  end

  def tool(assistant)
    tool_class = Class.new(Captain::Tools::HttpTool)
    tool_class.description(description)
    param_schema.each do |param|
      tool_class.param(
        param['name'].to_sym,
        type: param['type'],
        desc: param['description'],
        required: param.fetch('required', false)
      )
    end
    tool_class.new(assistant, self)
  end

  private

  def stringify_params(params)
    params.transform_keys(&:to_s).transform_values { |value| value.is_a?(Hash) ? value.transform_keys(&:to_s) : value }
  end
end
