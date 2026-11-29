# The safety net behind Tuntas AI's replies. When a reply never comes (the job was lost as a worker restarted, or the
# gateway accepted the request and never answered), the customer used to wait until the hourly auto-resolution while
# agents saw the chat as handled by Tuntas AI. Every minute, a pending conversation whose customer has waited longer than
# REPLY_DEADLINE without any reply goes to the team, with the assistant's handoff message.
class Captain::UnansweredConversationsHandoffJob < ApplicationJob
  queue_as :scheduled_jobs

  REPLY_DEADLINE = 2.minutes
  SOURCE = 'reply_timeout'.freeze

  def perform
    unanswered_conversations.find_each do |conversation|
      hand_off(conversation)
    rescue StandardError => e
      TuntasExceptionTracker.new(e, account: conversation.account).capture_exception
    end
  end

  private

  # waiting_since is stamped by the customer's first unanswered message and cleared by any reply, Tuntas AI's included.
  def unanswered_conversations
    Conversation.pending
                .where(inbox_id: CaptainInbox.select(:inbox_id))
                .where(waiting_since: ...REPLY_DEADLINE.ago)
  end

  def hand_off(conversation)
    assistant = conversation.inbox.captain_assistant
    return if assistant.blank? || Captain::MessageHookService.another_bot_answers?(conversation.inbox)

    Current.executed_by = assistant
    return unless move_to_team(conversation, assistant)

    conversation.dispatch_bot_handoff_event
    record_handoff(conversation, assistant)
    MessageTemplates::Template::OutOfOffice.perform_if_applicable(conversation) unless conversation.campaign_id?
  ensure
    Current.executed_by = nil
  end

  # False when the conversation stopped being Tuntas AI's in the meantime. The handoff message keeps waiting_since, so
  # the team's first reply counts from the customer's own message.
  def move_to_team(conversation, assistant)
    conversation.with_lock do
      next false unless conversation.pending?

      message = conversation.messages.build(
        account_id: conversation.account_id, inbox_id: conversation.inbox_id, message_type: :outgoing,
        content: assistant.handoff_message, sender: assistant
      )
      message.preserve_waiting_since = true
      message.save!
      conversation.bot_handoff!(dispatch_event: false)
      true
    end
  end

  def record_handoff(conversation, assistant)
    Rails.logger.info(
      "Captain reply timeout handoff account_id=#{conversation.account_id} conversation_id=#{conversation.display_id}"
    )
    return unless conversation.account.feature_enabled?('captain_integration_v2')

    Captain::ConversationEvents.handed_off(
      conversation: conversation, assistant: assistant, source: SOURCE, reason_category: :tool_failure, at: Time.zone.now
    )
  end
end
