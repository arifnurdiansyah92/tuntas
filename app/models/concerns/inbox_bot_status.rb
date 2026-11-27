module InboxBotStatus
  extend ActiveSupport::Concern

  # Conversations of an inbox with an active bot (an agent bot, Dialogflow or a Captain assistant) start
  # pending, so the bot answers first.
  def active_bot?
    external_bot_active? || captain_active?
  end

  def external_bot_active?
    agent_bot_inbox&.active? || dialogflow_active?
  end

  private

  def dialogflow_active?
    hooks.exists?(app_id: %w[dialogflow], status: 'enabled')
  end
end
