# Delivery record of a one-off WhatsApp campaign for one contact: created when the campaign sends (or
# skips) the contact, then advanced by WhatsApp status webhooks (Campaigns::UpdateRecipientStatusJob).
class CampaignRecipient < ApplicationRecord
  belongs_to :account
  belongs_to :campaign
  belongs_to :contact
  belongs_to :inbox

  enum :status, { queued: 0, sent: 1, delivered: 2, read: 3, failed: 4, skipped: 5 }

  # Receipts can arrive out of order; a recipient never moves back down this progression.
  PROGRESSION = %w[queued sent delivered read].freeze

  def update_from_whatsapp_status!(status:, timestamp: nil, errors: nil)
    at = timestamp.present? ? Time.zone.at(timestamp.to_i) : Time.current
    case status.to_s
    when 'sent' then advance_to('sent', sent_at: sent_at || at)
    when 'delivered' then advance_to('delivered', delivered_at: at)
    when 'read' then advance_to('read', read_at: at)
    when 'failed' then fail_with(Array(errors).first, at)
    end
    save!
  end

  private

  def advance_to(new_status, timestamps)
    assign_attributes(timestamps)
    self.status = new_status if failed? || PROGRESSION.index(new_status) > PROGRESSION.index(status).to_i
  end

  def fail_with(error, at)
    error = error.to_h.with_indifferent_access
    self.status = :failed
    self.failed_at = at
    self.error_code = error[:code]&.to_s
    self.error_title = error[:title].presence
    self.error_message = error[:error_user_msg].presence || error.dig(:error_data, :details).presence || error[:message].presence
  end
end
