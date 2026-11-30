# Decides whether a website visitor's message continues their latest chat or starts a new one, like a tawk.to session.
#
# The widget sends a visit id (app/javascript/widget/helpers/visitSession.js) that survives refreshes and spans the
# site's open tabs, and changes once the visitor closed them all. A message continues the latest chat only while that
# chat is still open and belongs to the same visit; otherwise it starts a new chat, which rings for the team like any
# new one. The previous chat, if still open, is resolved so the team does not see two open chats from one visitor.
# The visitor still sees the earlier chats as history (Api::V1::Widget::MessagesController#index).
class Widget::ConversationVisitService
  VISIT_KEY = 'visit_id'.freeze

  pattr_initialize [:conversation, :visit_id]

  def continue?
    return false if conversation.blank?
    # A muted chat stays resolved and keeps swallowing the visitor's messages; a new chat would undo the mute.
    return true if conversation.muted?
    return false if conversation.resolved?
    # No visit id: a widget without visit tracking (storage blocked, old cached script); keep the chat going.
    return true if visit_id.blank?

    known_visit = conversation.additional_attributes.to_h[VISIT_KEY]
    # Chats from before visit tracking adopt the current visit instead of being split.
    known_visit.blank? || known_visit == visit_id
  end

  # Records the visit on a chat that continues, so a later visit can tell it apart.
  def remember_visit!
    return if visit_id.blank? || conversation.resolved? || conversation.additional_attributes.to_h[VISIT_KEY] == visit_id

    conversation.update!(additional_attributes: conversation.additional_attributes.to_h.merge(VISIT_KEY => visit_id))
  end

  def end_previous_chat!
    return if conversation.blank? || conversation.resolved?

    conversation.resolved_for_new_visit = true
    conversation.update!(status: :resolved)
  end
end
