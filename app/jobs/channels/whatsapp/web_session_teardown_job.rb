# After a QR-linked WhatsApp inbox is deleted: unlink the number from the phone and drop the gateway session.
class Channels::Whatsapp::WebSessionTeardownJob < ApplicationJob
  queue_as :low

  def perform(session_id)
    Whatsapp::WebGateway.new(session_id).destroy
  end
end
