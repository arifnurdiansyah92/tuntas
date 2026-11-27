class AuditLog < Audited::Audit
  scope :for_account, lambda { |account_id|
    where(associated_type: 'Account', associated_id: account_id)
      .or(where(auditable_type: 'Account', auditable_id: account_id))
  }

  # sign_in / sign_out entries: one per account of the user, so each account's log shows them.
  def self.record_session_event(user, action, request)
    user.account_users.each do |account_user|
      create!(auditable: user, associated_type: 'Account', associated_id: account_user.account_id, action: action,
              user: user, remote_address: request.remote_ip, request_uuid: request.uuid)
    end
  end
end
