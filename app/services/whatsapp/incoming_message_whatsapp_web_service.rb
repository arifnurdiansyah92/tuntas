# Inbound events of a QR-linked inbox (provider whatsapp_web), in the same shape as WhatsApp's own webhooks. Media is
# fetched from the wa-gateway right after the event. When the gateway says the media is gone, the message is kept
# without the file; any other download failure releases the dedup lock and raises, so the job's retry fetches it again
# instead of skipping the message as already handled.
class Whatsapp::IncomingMessageWhatsappWebService < Whatsapp::IncomingMessageBaseService
  MEDIA_GONE_STATUSES = %w[404 410].freeze

  private

  def process_messages
    super
  rescue Down::Error
    Whatsapp::MessageDedupLock.new(messages_data.first[:id]).release!
    raise
  end

  def download_attachment_file(attachment_payload)
    super
  rescue Down::ClientError => e
    raise unless MEDIA_GONE_STATUSES.include?(e.response&.code.to_s)

    Rails.logger.warn("[WHATSAPP_WEB] media #{attachment_payload[:id]} is gone (HTTP #{e.response.code}); keeping the message without it")
    nil
  end
end
