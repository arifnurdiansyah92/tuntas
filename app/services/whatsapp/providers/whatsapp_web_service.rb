# Provider for WhatsApp numbers linked to an inbox by scanning a QR code (provider whatsapp_web). Messages go through the
# wa-gateway service (Whatsapp::WebGateway), which also refuses chats without a customer message in the last 24 hours.
# A linked device has no templates, so template sends fail instead of reaching WhatsApp.
class Whatsapp::Providers::WhatsappWebService < Whatsapp::Providers::BaseService
  def send_message(recipient, message)
    return send_attachments(recipient, message) if message.attachments.present?

    gateway.send_text(to: recipient, text: text_of(message), reply_to: quoted_message(message))
  rescue Whatsapp::WebGateway::Error => e
    mark_failed(message, e.code)
  end

  def send_template(_recipient, _template_info, message)
    mark_failed(message, 'templates_unsupported')
  end

  def sync_templates
    whatsapp_channel.update!(message_templates: [], message_templates_last_updated: Time.current)
  end

  def validate_provider_config?
    Whatsapp::WebGateway.configured?
  end

  def media_url(media_id)
    Whatsapp::WebGateway.media_url(session_id, media_id)
  end

  def api_headers
    Whatsapp::WebGateway.auth_headers
  end

  private

  def gateway
    @gateway ||= Whatsapp::WebGateway.new(session_id)
  end

  def session_id
    whatsapp_channel.provider_config['session_id']
  end

  # Each attachment is its own WhatsApp message; the text rides along as the caption of the first one.
  def send_attachments(recipient, message)
    caption = message.content.present? ? message.outgoing_content : nil
    ids = message.attachments.each_with_index.map do |attachment, index|
      attachment.file.blob.open do |file|
        gateway.send_file(to: recipient, io: file, filename: attachment.file.filename.to_s,
                          content_type: attachment.file.content_type, caption: index.zero? ? caption : nil)
      end
    end
    ids.first
  end

  # Buttons and lists do not render on a linked device, so the options of a select message go out as a numbered list.
  def text_of(message)
    return message.outgoing_content unless message.content_type == 'input_select'

    options = message.content_attributes['items'].each_with_index.map { |item, index| "#{index + 1}. #{item['title']}" }
    [message.outgoing_content, options.join("\n")].compact_blank.join("\n\n")
  end

  def quoted_message(message)
    external_id = message.content_attributes[:in_reply_to_external_id]
    quoted = external_id.present? && message.conversation.messages.find_by(source_id: external_id)
    return unless quoted

    { id: external_id, from_me: !quoted.incoming?, text: quoted.content.to_s }
  end

  def mark_failed(message, code)
    message.external_error = I18n.t("errors.whatsapp_web.#{code}", default: I18n.t('errors.whatsapp_web.send_failed'))
    message.status = :failed
    message.save!
    nil
  end
end
