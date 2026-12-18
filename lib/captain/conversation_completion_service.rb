class Captain::ConversationCompletionService
  FEATURE = 'conversation_completion'.freeze
  ATTEMPTS = 2
  # The model answered, but not in a form that can be read: no decision either way (complete is nil).
  UNREADABLE = { complete: nil, reason: 'Invalid response format' }.freeze

  pattr_initialize [:account!, :conversation_display_id!]

  def perform
    return { complete: false, reason: 'No messages found' } if transcript_messages.blank?
    return { complete: false, reason: I18n.t('captain.disabled') } unless account.feature_enabled?('captain_tasks')
    return { complete: false, reason: I18n.t('captain.api_key_missing') } if system_api_key.blank?

    evaluate
  rescue StandardError => e
    { complete: false, reason: e.message }
  end

  private

  def conversation
    @conversation ||= account.conversations.find_by(display_id: conversation_display_id)
  end

  # Without the WhatsApp app's automatic greeting: its "an admin will reply soon" reads as a follow-up still owed.
  def transcript_messages
    @transcript_messages ||= conversation.messages
                                         .where(message_type: [:incoming, :outgoing])
                                         .where(private: false)
                                         .order(:created_at)
                                         .reject(&:external_auto_reply?)
  end

  # Models behind OpenAI-compatible gateways (DeepSeek, for one) do not all keep to the JSON schema: an unreadable
  # answer is asked once more before giving up.
  def evaluate
    result = nil
    Llm::Config.with_api_key(system_api_key, api_base: api_base) do |context|
      ATTEMPTS.times do
        content = ask(context)
        break if (result = parse_result(content))

        Rails.logger.warn("[CAPTAIN] unreadable completion evaluation account=#{account.id} conversation=#{conversation_display_id} " \
                          "content=#{content.class}(#{content.to_s.length} chars)")
      end
    end
    result || UNREADABLE
  end

  def ask(context)
    chat = context.chat(model: model)
    chat.with_instructions(system_prompt)
    chat.with_schema(Captain::ConversationCompletionSchema).ask(evaluation_context).content
  end

  # A JSON object with a true/false "complete", also when it comes back as text, bare or in ```json fences.
  def parse_result(content)
    content = parse_json(content) if content.is_a?(String)
    return unless content.is_a?(Hash) && [true, false].include?(content['complete'])

    { complete: content['complete'], reason: content['reason'] }
  end

  def parse_json(text)
    JSON.parse(text.strip.delete_prefix('```json').delete_prefix('```').delete_suffix('```'))
  rescue JSON::ParserError
    nil
  end

  def model
    if TuntasApp.self_hosted_enterprise?
      account.captain_models&.dig(FEATURE).presence ||
        InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_MODEL')&.value.presence ||
        Llm::Models.default_model_for(FEATURE)
    else
      Llm::Models.default_model_for(FEATURE)
    end
  end

  def system_prompt
    <<~PROMPT
      You evaluate whether a customer support conversation is complete.
      A conversation is complete when the customer's request has been fully addressed and no follow-up from either side is pending.
      Answer with complete: false when a question is unanswered, a follow-up was promised, or the customer is still waiting.
      Reply with only a JSON object: {"complete": true or false, "reason": "one short sentence"}.
    PROMPT
  end

  def evaluation_context
    transcript = transcript_messages.map { |message| "#{speaker_label(message)}: #{message.content_for_llm}" }.join("\n")
    <<~CONTEXT
      Conversation status: #{conversation.status}

      Conversation transcript:
      #{transcript}
    CONTEXT
  end

  def speaker_label(message)
    return 'Customer' if message.incoming?
    return 'Captain' if message.sender_type == 'Captain::Assistant'

    'Agent'
  end

  def system_api_key
    @system_api_key ||= InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value
  end

  def api_base
    Llm::Config.openai_api_base
  end
end
