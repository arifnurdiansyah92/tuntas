module Channelable
  extend ActiveSupport::Concern
  SENSITIVE_ATTRIBUTE_PATTERN = /token|secret|password|api_key|provider_config|credential/i
  included do
    validates :account_id, presence: true
    belongs_to :account
    has_one :inbox, as: :channel, dependent: :destroy_async, touch: true
    after_update :create_audit_log_entry
  end

  # Channel settings belong to the inbox in the account audit log. Credentials are left out.
  def create_audit_log_entry
    return if inbox.blank?

    changes = saved_changes.except('created_at', 'updated_at').reject { |key, _| key.match?(SENSITIVE_ATTRIBUTE_PATTERN) }
    return if changes.blank?

    inbox.audits.create!(action: 'update', associated: account, audited_changes: changes)
  end
end

Channelable.prepend_mod_with('Channelable')
