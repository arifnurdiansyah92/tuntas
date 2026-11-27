class Whatsapp::OneoffCampaignService
  # Receives the provider error of a failed send (providers report it through these message writers).
  SendError = Struct.new(:external_error, :status) do
    def save!; end
  end

  pattr_initialize [:campaign!]

  def perform
    validate_campaign!
    process_audience(extract_audience_labels)
    campaign.completed!
  end

  private

  delegate :inbox, to: :campaign
  delegate :channel, to: :inbox

  def validate_campaign_type!
    raise "Invalid campaign #{campaign.id}" unless whatsapp_campaign? && campaign.one_off?
  end

  def whatsapp_campaign?
    campaign.inbox.inbox_type == 'Whatsapp'
  end

  def validate_campaign_status!
    raise 'Completed Campaign' if campaign.completed?
  end

  def validate_provider!
    raise 'WhatsApp Cloud provider required' if channel.provider != 'whatsapp_cloud'
  end

  def validate_feature_flag!
    raise 'WhatsApp campaigns feature not enabled' unless campaign.account.feature_enabled?(:whatsapp_campaign)
  end

  def validate_campaign!
    validate_campaign_type!
    validate_campaign_status!
    validate_provider!
    validate_feature_flag!
  end

  def extract_audience_labels
    audience_label_ids = campaign.audience.select { |audience| audience['type'] == 'Label' }.pluck('id')
    campaign.account.labels.where(id: audience_label_ids).pluck(:title)
  end

  def process_contact(contact)
    Rails.logger.info "Processing contact: #{contact.name} (#{contact.phone_number})"

    if contact.phone_number.blank?
      Rails.logger.info "Skipping contact #{contact.name} - no phone number"
      return record_recipient(contact, :skipped, error_message: 'Contact has no phone number')
    end

    if campaign.template_params.blank?
      Rails.logger.error "Skipping contact #{contact.name} - no template_params found for WhatsApp campaign"
      return record_recipient(contact, :skipped, error_message: 'Campaign has no template parameters')
    end

    processed_template_params = process_liquid_template_params(contact)
    return record_recipient(contact, :skipped, error_message: 'Template variables resolved to blank values') if processed_template_params.nil?

    deliver_to(contact, processed_template_params)
  end

  # Sends the template and records the outcome; the source_id lets WhatsApp receipts find the recipient.
  def deliver_to(contact, template_params)
    send_error = SendError.new
    source_id = send_whatsapp_template_message(to: contact.phone_number, template_params: template_params, error_sink: send_error)
    if source_id.present?
      record_recipient(contact, :sent, source_id: source_id, sent_at: Time.current)
    else
      record_recipient(contact, :failed, failed_at: Time.current, error_message: send_error.external_error || 'Message could not be sent')
    end
  end

  def record_recipient(contact, status, **attributes)
    CampaignRecipient.find_or_initialize_by(campaign: campaign, contact: contact)
                     .update!(account_id: campaign.account_id, inbox_id: campaign.inbox_id, status: status, **attributes)
  end

  def process_audience(audience_labels)
    contacts = campaign.account.contacts.tagged_with(audience_labels, any: true)
    Rails.logger.info "Processing #{contacts.count} contacts for campaign #{campaign.id}"

    contacts.each { |contact| process_contact(contact) }

    Rails.logger.info "Campaign #{campaign.id} processing completed"
  end

  def process_liquid_template_params(contact)
    liquid_processor = Whatsapp::LiquidTemplateProcessorService.new(campaign: campaign, contact: contact)
    processed_template_params = liquid_processor.process_template_params(campaign.template_params)

    Rails.logger.info "Skipping contact #{contact.name} - liquid variables resolved to blank values" if processed_template_params.nil?

    processed_template_params
  rescue StandardError => e
    Rails.logger.error "Failed to process liquid template params for contact #{contact.name}: #{e.message}"
    nil
  end

  def send_whatsapp_template_message(to:, template_params:, error_sink: nil)
    processor = Whatsapp::TemplateProcessorService.new(
      channel: channel,
      template_params: template_params
    )

    name, namespace, lang_code, processed_parameters = processor.call

    return if name.blank?

    channel.send_template(to, {
                            name: name,
                            namespace: namespace,
                            lang_code: lang_code,
                            parameters: processed_parameters
                          }, error_sink)

  rescue StandardError => e
    Rails.logger.error "Failed to send WhatsApp template message to #{to}: #{e.message}"
    Rails.logger.error "Backtrace: #{e.backtrace.first(5).join('\n')}"
    error_sink.external_error = e.message if error_sink
    # continue processing remaining contacts
    nil
  end
end

Whatsapp::OneoffCampaignService.prepend_mod_with('Whatsapp::OneoffCampaignService')
