class MessageTemplates::Template::EmailCollect
  pattr_initialize [:conversation!]

  def perform
    ActiveRecord::Base.transaction do
      # Messages created together (as around a handoff) run their hooks in parallel jobs, and the caller's copy of the
      # conversation can be stale: both checks read a fresh copy under its row lock, so only the first run adds the
      # prompt, and never in a resolved chat. with_lock would reload the caller's copy instead, raising if it has unsaved
      # changes and losing the saved changes its own commit callbacks still read.
      locked = Conversation.lock.find(conversation.id)
      next if locked.resolved? || locked.messages.input_email.exists?

      conversation.messages.create!(ways_to_reach_you_message_params)
      conversation.messages.create!(email_input_box_template_message_params)
    end
  rescue StandardError => e
    TuntasExceptionTracker.new(e, account: conversation.account).capture_exception
    true
  end

  private

  delegate :contact, :account, to: :conversation
  delegate :inbox, to: :message

  def ways_to_reach_you_message_params
    content = I18n.t('conversations.templates.ways_to_reach_you_message_body',
                     account_name: account.name)

    {
      account_id: @conversation.account_id,
      inbox_id: @conversation.inbox_id,
      message_type: :template,
      content: content
    }
  end

  def email_input_box_template_message_params
    content = I18n.t('conversations.templates.email_input_box_message_body',
                     account_name: account.name)

    {
      account_id: @conversation.account_id,
      inbox_id: @conversation.inbox_id,
      message_type: :template,
      content_type: :input_email,
      content: content
    }
  end
end
