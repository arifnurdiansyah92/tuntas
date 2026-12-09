# Linking a WhatsApp number to a QR inbox: show the gateway session (with the QR code while pairing), start pairing for
# the inbox's own number, or unlink it. Admins only.
class Api::V1::Accounts::Inboxes::WhatsappWebSessionsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  rescue_from Whatsapp::WebGateway::Error do |error|
    render json: { error: error.code }, status: :service_unavailable
  end

  def show
    render json: gateway.status
  end

  def create
    render json: gateway.connect(expected_phone: @inbox.channel.phone_number.delete_prefix('+'))
  end

  def destroy
    render json: gateway.logout
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    raise ActiveRecord::RecordNotFound unless @inbox.channel.try(:whatsapp_web?)
  end

  def gateway
    Whatsapp::WebGateway.new(@inbox.channel.provider_config['session_id'])
  end
end
