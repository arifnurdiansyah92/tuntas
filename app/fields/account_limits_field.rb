require 'administrate/field/base'

# Super admin editor for per-account usage limits (data: the Account#limits jsonb). Blank values fall
# back to the installation defaults (see Account#usage_limits).
class AccountLimitsField < Administrate::Field::Base
  LIMIT_KEYS = %w[agents captain_responses captain_documents].freeze

  def value_for(key)
    data.to_h.with_indifferent_access[key]
  end

  def to_s
    LIMIT_KEYS.filter_map { |key| "#{key}: #{value_for(key)}" if value_for(key).present? }.join(', ')
  end
end
