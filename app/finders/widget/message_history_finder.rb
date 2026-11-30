# MessageFinder over every chat a website visitor had in an inbox, so the widget shows their earlier chats as history
# above the current one. Paging by message id works across chats because ids only grow.
class Widget::MessageHistoryFinder < MessageFinder
  private

  def conversation_messages
    Message.where(conversation_id: @conversation.select(:id))
           .includes(:attachments, :conversation, :sender, sender: { avatar_attachment: [:blob] })
  end
end
