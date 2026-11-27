class ConversationPolicy < ApplicationPolicy
  def index?
    true
  end

  def destroy?
    administrator?
  end

  def show?
    return true if agent_bot?
    return custom_role_can_view_conversation? if custom_role.present?

    administrator? || agent_can_view_conversation?
  end

  private

  def custom_role
    account_user&.custom_role
  end

  # Mirrors Conversations::PermissionFilterService, so a custom role can open exactly the conversations
  # it is allowed to list.
  def custom_role_can_view_conversation?
    permissions = custom_role.permissions
    return true if permissions.include?('conversation_manage')
    return true if permissions.include?('conversation_unassigned_manage') && unassigned? && agent_can_view_conversation?
    return false unless permissions.intersect?(Conversations::PermissionFilterService::CONVERSATION_PERMISSIONS)

    assigned_to_user? || participant?
  end

  def unassigned?
    record.assignee_id.nil? && record.assignee_agent_bot_id.nil?
  end

  def agent_can_view_conversation?
    inbox_access? || team_access?
  end

  def administrator?
    account_user&.administrator?
  end

  def agent_bot?
    user.is_a?(AgentBot)
  end

  def inbox_access?
    user.inboxes.where(account_id: account&.id).exists?(id: record.inbox_id)
  end

  def team_access?
    return false if record.team_id.blank?

    user.teams.where(account_id: account&.id).exists?(id: record.team_id)
  end

  def assigned_to_user?
    record.assignee_id == user.id
  end

  def participant?
    record.conversation_participants.exists?(user_id: user.id)
  end
end

ConversationPolicy.prepend_mod_with('ConversationPolicy')
