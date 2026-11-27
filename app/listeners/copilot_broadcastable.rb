# ActionCableListener events for Captain Copilot.
module CopilotBroadcastable
  # Copilot replies are generated in a background job; deliver them to the agent who owns the thread.
  def copilot_message_created(event)
    copilot_message = event.data[:copilot_message]
    copilot_thread = copilot_message.copilot_thread

    broadcast(copilot_thread.account, [copilot_thread.user.pubsub_token], Events::Types::COPILOT_MESSAGE_CREATED,
              copilot_message.push_event_data)
  end
end
