# Applies one event of the WhatsApp QR gateway to its inbox. Message and status payloads have the shape of WhatsApp's
# own webhooks, so they go through the regular WhatsApp inbound service; session events toggle the inbox's
# "reconnect" prompt (banner + admin email).
class Webhooks::WhatsappWebEventsJob < MutexApplicationJob
  queue_as :low
  # Same budget as Webhooks::WhatsappEventsJob: the retries outlast the 30s lock held while a message is stored.
  retry_on LockAcquisitionError, wait: 2.seconds, attempts: 20

  # The gateway's error codes for a link that only an admin can restore.
  RECONNECT_ERRORS = %w[logged_out stream_replaced temporary_ban client_outdated connect_failure].freeze

  def perform(channel_id, payload)
    channel = Channel::Whatsapp.find_by(id: channel_id)
    return if channel.blank? || !channel.account.active?

    data = payload['data'].with_indifferent_access
    case payload['event']
    when 'message' then process_message(channel, data)
    when 'status' then data[:statuses].each { |status| incoming_service(channel, { statuses: [status] }).perform }
    when 'session' then process_session(channel, data)
    end
  end

  private

  # Serialized per (inbox, contact) like WhatsappEventsJob, so an album's messages land in one conversation.
  def process_message(channel, data)
    key = format(::Redis::Alfred::WHATSAPP_MESSAGE_MUTEX, inbox_id: channel.inbox.id, sender_id: contact_id(data))
    with_lock(key, 30.seconds) do
      incoming_service(channel, data, outgoing_echo: data[:message_echoes].present?).perform
    end
  end

  def contact_id(data)
    return data[:message_echoes].first.values_at(:to, :to_user_id).compact_blank.first if data[:message_echoes].present?

    data[:messages].first.values_at(:from, :from_user_id).compact_blank.first
  end

  # The gateway reports the state again after it restarts; the admins hear about a broken link once.
  def process_session(channel, data)
    if data[:status] == 'connected'
      channel.reauthorized!
    elsif RECONNECT_ERRORS.include?(data[:error]) && !channel.reauthorization_required?
      channel.prompt_reauthorization!
    end
  end

  def incoming_service(channel, params, outgoing_echo: false)
    Whatsapp::IncomingMessageWhatsappWebService.new(inbox: channel.inbox, params: params.with_indifferent_access, outgoing_echo: outgoing_echo)
  end
end
