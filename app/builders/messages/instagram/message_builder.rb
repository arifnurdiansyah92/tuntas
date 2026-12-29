class Messages::Instagram::MessageBuilder < Messages::Instagram::BaseMessageBuilder
  def initialize(messaging, inbox, outgoing_echo: false)
    super(messaging, inbox, outgoing_echo: outgoing_echo)
  end

  private

  def message_already_exists?
    super || (@outgoing_echo && Instagram::MessageId.sent?(message_identifier))
  end

  def find_message_by_source_id(source_id)
    return unless source_id

    @message = Message.find_by(source_id: Instagram::MessageId.aliases(source_id))
  end

  def message_reply_attributes
    source_id = super
    return if source_id.blank?

    @inbox.messages.find_by(source_id: Instagram::MessageId.aliases(source_id))&.source_id || source_id
  end

  # Meta's download links can fail; the customer's message is still worth keeping.
  def attach_file(attachment, file_url)
    super
  rescue Down::Error => e
    Rails.logger.warn("Failed to download Instagram attachment: #{e.message}")
  end

  def get_story_object_from_source_id(source_id)
    url = "#{Instagram::GraphApi.base_url}/#{source_id}?fields=story,from&access_token=#{@inbox.channel.access_token}"

    response = HTTParty.get(url)

    return JSON.parse(response.body).with_indifferent_access if response.success?

    # Create message first if it doesn't exist
    @message ||= conversation.messages.create!(message_params)
    handle_error_response(response)
    nil
  end

  def handle_error_response(response)
    parsed_response = JSON.parse(response.body)
    error_code = parsed_response.dig('error', 'code')

    # https://developers.facebook.com/docs/messenger-platform/error-codes
    # Access token has expired or become invalid.
    channel.authorization_error! if error_code == 190

    # There was a problem scraping data from the provided link.
    # https://developers.facebook.com/docs/graph-api/guides/error-handling/ search for error code 1609005
    if error_code == 1_609_005
      @message.attachments.destroy_all
      @message.update(content: I18n.t('conversations.messages.instagram_deleted_story_content'))
    end

    Rails.logger.error("[InstagramStoryFetchError]: #{parsed_response.dig('error', 'message')} #{error_code}")
  end
end
