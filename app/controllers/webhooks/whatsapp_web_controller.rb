# Events from the WhatsApp QR gateway (services/wa-gateway) for one linked-device session. Only signed requests are
# accepted; an unknown session answers 404 so the gateway stops retrying events of a deleted inbox.
class Webhooks::WhatsappWebController < ActionController::API
  def process_payload
    return head :unauthorized unless signed?

    payload = JSON.parse(request.raw_post)
    # The signature covers the body, so the body's session must be the one in the URL (no replay to another session).
    return head :unauthorized unless payload['session_id'] == params[:session_id]

    channel = Channel::Whatsapp.where(provider: 'whatsapp_web').find_by("provider_config ->> 'session_id' = ?", params[:session_id])
    return head :not_found if channel.blank?

    Webhooks::WhatsappWebEventsJob.perform_later(channel.id, payload)
    head :ok
  end

  private

  def signed?
    Whatsapp::WebGateway.valid_signature?(
      timestamp: request.headers['X-Tuntas-Timestamp'], body: request.raw_post, signature: request.headers['X-Tuntas-Signature']
    )
  end
end
