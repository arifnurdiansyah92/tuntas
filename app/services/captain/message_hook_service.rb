# Bridges incoming customer messages to the Captain assistant: records demand
# eligibility, enforces the response quota, and schedules the response builder.
# Invoked from MessageTemplates::HookExecutionService on every created message.
class Captain::MessageHookService
  # Customers often send a burst: a photo and then the question, or two quick lines. Every message schedules a
  # response a moment later, and the job of an older message in the burst stands down, so the latest one answers the
  # whole burst once (Captain::Conversation::ResponseBuilderJob).
  BURST_WAIT_SECONDS = 3
  ATTACHMENT_BURST_WINDOW = 30.seconds

  pattr_initialize [:message!]

  delegate :conversation, :inbox, to: :message
  delegate :account, to: :conversation

  # Tuntas AI stays silent in an inbox where an agent bot or an integration (Dialogflow, for one) answers instead.
  def self.another_bot_answers?(inbox)
    inbox.agent_bot.present? || Integrations::Hook.exists?(inbox_id: inbox.id, status: :enabled)
  end

  def perform
    return unless captain_applicable?

    record_eligibility if captain_v2?
    return unless conversation.pending?
    return handle_quota_exceeded if quota_exceeded?

    schedule_response_job
  end

  # Templates (greeting, out-of-office, email collect) stay silent while Captain
  # owns the conversation; once handed off (open) they behave as usual.
  def suppress_templates?
    assistant.present? && conversation.pending?
  end

  private

  def assistant
    return @assistant if defined?(@assistant)

    @assistant = inbox.captain_assistant
  end

  def captain_applicable?
    message.incoming? && assistant.present? && !self.class.another_bot_answers?(inbox)
  end

  def captain_v2?
    account.feature_enabled?('captain_integration_v2')
  end

  def record_eligibility
    Captain::ConversationOutcomeTracker
      .new(conversation: conversation, assistant: assistant)
      .record_eligibility(at: message.created_at)
  end

  def quota_exceeded?
    account.usage_limits.dig(:captain, :responses, :current_available).zero?
  end

  def handle_quota_exceeded
    conversation.bot_handoff!
    Captain::ConversationEvents.handed_off(
      conversation: conversation, assistant: assistant, source: 'usage_limit', reason_category: :usage_limit, at: Time.zone.now
    )
  end

  def schedule_response_job
    Captain::Conversation::ResponseBuilderJob.set(wait: response_wait_seconds.seconds).perform_later(conversation, assistant, message.id)
  end

  # Attachments add a second each so multi-file uploads land in one response. Captain V2 counts the attachments of the
  # whole recent burst.
  def response_wait_seconds
    BURST_WAIT_SECONDS + (captain_v2? ? burst_attachment_count : message.attachments.size)
  end

  def burst_attachment_count
    recent_message_ids = conversation.messages.captain_response_triggering
                                     .where(created_at: ATTACHMENT_BURST_WINDOW.ago..)
                                     .select(:id)
    Attachment.where(message_id: recent_message_ids).count
  end
end
