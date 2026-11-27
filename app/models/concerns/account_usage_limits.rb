# Usage limits of an account: agent seats and Captain documents/responses.
#
# A limit comes from the account's own `limits` (set in the super admin), then from the installation
# (ACCOUNT_AGENTS_LIMIT, or the per-plan CAPTAIN_CLOUD_PLAN_LIMITS), and is otherwise effectively
# unlimited (TuntasApp.max_limit). Documents are counted live; responses are tracked in custom_attributes
# and reset monthly by Captain::ResetResponseUsageJob.
module AccountUsageLimits
  extend ActiveSupport::Concern

  def usage_limits
    {
      agents: agent_limit,
      inboxes: TuntasApp.max_limit.to_i,
      captain: {
        documents: usage_entry(captain_limit(:documents), captain_documents.count),
        responses: usage_entry(captain_limit(:responses), custom_attributes['captain_responses_usage'])
      }
    }
  end

  def captain_monthly_limit
    plan_limits = installation_json('CAPTAIN_CLOUD_PLAN_LIMITS')[plan_name]
    return plan_limits.with_indifferent_access if plan_limits.is_a?(Hash)

    { documents: TuntasApp.max_limit, responses: TuntasApp.max_limit }.with_indifferent_access
  end

  def increment_response_usage
    write_usage_counter('captain_responses_usage', increment: 1)
  end

  def reset_response_usage
    write_usage_counter('captain_responses_usage', value: 0)
  end

  def update_document_usage
    write_usage_counter('captain_documents_usage', value: captain_documents.count)
  end

  # Interval between automatic Captain document re-syncs, from the per-plan hours in
  # CAPTAIN_DOCUMENT_AUTO_SYNC_INTERVALS (self-hosted installs without a plan use the `enterprise`
  # entry). nil disables auto-sync.
  def captain_document_sync_interval
    hours = installation_json('CAPTAIN_DOCUMENT_AUTO_SYNC_INTERVALS')[sync_plan_name]
    hours.is_a?(Integer) && hours.positive? ? hours.hours : nil
  end

  private

  def agent_limit
    (limits.to_h['agents'].presence || InstallationConfig.find_by(name: 'ACCOUNT_AGENTS_LIMIT')&.value.presence || TuntasApp.max_limit).to_i
  end

  def captain_limit(kind)
    (limits.to_h["captain_#{kind}"].presence || captain_monthly_limit[kind]).to_i
  end

  def usage_entry(total, consumed)
    consumed = [consumed.to_i, 0].max
    { total_count: total, consumed: consumed, current_available: (total - consumed).clamp(0, total) }
  end

  def plan_name
    custom_attributes['plan_name'].to_s.downcase
  end

  def sync_plan_name
    plan_name.presence || (TuntasApp.self_hosted_enterprise? ? 'enterprise' : nil)
  end

  def installation_json(name)
    value = InstallationConfig.find_by(name: name)&.value
    parsed = value.is_a?(String) ? JSON.parse(value) : value
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end

  # Usage counters are bookkeeping, not account settings: they are written straight to the row (atomically,
  # so concurrent Captain replies are not lost) without callbacks, so they never show up in the audit log.
  def write_usage_counter(key, value: nil, increment: nil)
    new_value = if increment
                  "COALESCE((custom_attributes ->> :key)::integer, 0) + #{increment.to_i}"
                else
                  value.to_i.to_s
                end
    sql = <<~SQL.squish
      UPDATE accounts
      SET custom_attributes = jsonb_set(COALESCE(custom_attributes, '{}'::jsonb), ARRAY[:key], to_jsonb(#{new_value}))
      WHERE id = :id
      RETURNING (custom_attributes ->> :key)::integer
    SQL
    stored = self.class.connection.select_value(self.class.sanitize_sql([sql, { key: key, id: id }]))
    custom_attributes[key] = stored
    clear_attribute_change(:custom_attributes)
    stored
  end
end
