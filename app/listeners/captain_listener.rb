class CaptainListener < BaseListener
  def conversation_resolved(event)
    conversation = event.data[:conversation]
    assistant = conversation.inbox.captain_assistant || learning_assistant(conversation)
    return if assistant.blank?

    generate_contact_notes(assistant, conversation) if assistant.config['feature_memory'].present?
    Captain::Llm::ConversationFaqJob.perform_later(conversation, assistant) if assistant.config['feature_faq'].present?

    Captain::ConversationOutcomeTracker
      .new(conversation: conversation, assistant: assistant)
      .record_resolution(at: event.timestamp)
  end

  def message_updated(event)
    message = event.data[:message]
    return unless message.input_csat?

    response = CsatSurveyResponse.find_by(message_id: message.id)
    return if response.blank?

    Captain::ConversationOutcomeTracker
      .new(conversation: message.conversation, assistant: nil)
      .record_csat(response: response)
  end

  private

  def generate_contact_notes(assistant, conversation)
    Captain::Llm::ContactNotesService.new(assistant, conversation).generate_and_update_notes
  end

  # An assistant can learn from an inbox it does not answer in. Attaching it to the inbox
  # (CaptainInbox) would also make it reply and start conversations as pending, which a
  # human-only inbox such as a ticket queue must avoid; listing the inbox id in the
  # assistant's config['learn_from_inbox_ids'] instead lets resolved conversations there
  # feed FAQ suggestions and contact notes while humans keep answering.
  def learning_assistant(conversation)
    conversation.account.captain_assistants.detect do |assistant|
      Array(assistant.config['learn_from_inbox_ids']).map(&:to_i).include?(conversation.inbox_id)
    end
  end
end
