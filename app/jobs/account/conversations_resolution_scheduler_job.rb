class Account::ConversationsResolutionSchedulerJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Account.with_auto_resolve.find_each(batch_size: 100) do |account|
      Conversations::ResolutionJob.perform_later(account: account)
    end

    schedule_captain_resolutions
  end

  private

  # Captain resolves (or hands over) the pending conversations it handles once the customer has gone quiet.
  # Email inboxes are left alone (customers take longer to reply there), and so are inboxes where an external
  # bot owns the pending conversations.
  def schedule_captain_resolutions
    CaptainInbox.includes(:inbox, captain_assistant: :account).find_each(batch_size: 100) do |captain_inbox|
      next unless captain_resolution_enabled?(captain_inbox)

      Captain::InboxPendingConversationsResolutionJob.perform_later(captain_inbox.inbox)
    end
  end

  def captain_resolution_enabled?(captain_inbox)
    inbox = captain_inbox.inbox
    assistant = captain_inbox.captain_assistant
    return false if inbox.nil? || assistant.nil?
    return false if inbox.email? || inbox.external_bot_active?

    assistant.auto_resolve_mode != 'disabled'
  end
end
Account::ConversationsResolutionSchedulerJob.prepend_mod_with('Account::ConversationsResolutionSchedulerJob')
