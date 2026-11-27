# Applies a WhatsApp status webhook to the campaign recipient it belongs to. The receipt can beat the
# campaign sender to persisting the recipient's source_id, so a missing recipient is retried a few times.
class Campaigns::UpdateRecipientStatusJob < ApplicationJob
  class RecipientNotFound < StandardError; end

  queue_as :low
  retry_on RecipientNotFound, wait: 10.seconds, attempts: 5 do |_job, _error|
    # Not a campaign message (or one sent from outside Tuntas): nothing to track.
  end

  # Campaign template sends have no message record, so receipts that match no message may belong to a
  # campaign recipient.
  def self.track(inbox, status)
    perform_later(inbox.id, status.to_h.deep_stringify_keys) if inbox.campaigns.exists?
  end

  def perform(inbox_id, status)
    status = status.with_indifferent_access
    recipient = CampaignRecipient.find_by(inbox_id: inbox_id, source_id: status[:id])
    raise RecipientNotFound if recipient.nil?

    recipient.update_from_whatsapp_status!(status: status[:status], timestamp: status[:timestamp], errors: status[:errors])
  end
end
