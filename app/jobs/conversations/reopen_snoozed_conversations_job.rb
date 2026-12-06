class Conversations::ReopenSnoozedConversationsJob < ApplicationJob
  queue_as :low

  def perform
    Conversation.where(status: :snoozed).where(snoozed_until: 3.days.ago..Time.current).all.find_each(batch_size: 100) do |conversation|
      # Waking up counts as activity. Otherwise a conversation snoozed for longer than the account's
      # auto-resolve window is auto-resolved minutes after it reopens, before an agent gets back to it.
      conversation.update!(status: :open, last_activity_at: Time.current)
    end
  end
end
