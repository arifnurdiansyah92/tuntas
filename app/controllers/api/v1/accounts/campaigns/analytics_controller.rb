# Delivery analytics of a one-off WhatsApp campaign: totals per status and the recipients behind them.
class Api::V1::Accounts::Campaigns::AnalyticsController < Api::V1::Accounts::BaseController
  RESULTS_PER_PAGE = 25

  before_action :ensure_whatsapp_campaigns
  before_action :fetch_campaign

  def metrics
    counts = @campaign.campaign_recipients.group(:status).count
    count = ->(*statuses) { statuses.sum { |status| counts[status].to_i } }

    render json: {
      audience: counts.values.sum,
      sent: count.call('sent', 'delivered', 'read'),
      delivered: count.call('delivered', 'read'),
      read: count.call('read'),
      failed: count.call('failed'),
      skipped: count.call('skipped'),
      status_counts: counts
    }
  end

  def contacts
    recipients = @campaign.campaign_recipients.includes(:contact).order(:id)
    recipients = recipients.where(status: params[:status]) if CampaignRecipient.statuses.key?(params[:status])
    recipients = recipients.page(params[:page]).per(RESULTS_PER_PAGE)

    render json: {
      payload: recipients.map { |recipient| recipient_json(recipient) },
      meta: { current_page: recipients.current_page, total_pages: recipients.total_pages, total_count: recipients.total_count }
    }
  end

  private

  def ensure_whatsapp_campaigns
    raise Pundit::NotAuthorizedError unless Current.account.feature_enabled?(:whatsapp_campaign)
  end

  def fetch_campaign
    @campaign = Current.account.campaigns.find_by!(display_id: params[:campaign_id])
    authorize @campaign, :show?
  end

  def recipient_json(recipient)
    recipient.as_json(only: %i[id status source_id error_code error_title error_message message_content sent_at delivered_at
                               read_at failed_at])
             .merge(contact: recipient.contact.as_json(only: %i[id name phone_number email]))
  end
end
