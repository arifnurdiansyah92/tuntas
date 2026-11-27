require 'administrate/field/base'

# Super admin editor for an account's feature flags (data: Account#all_features, name => enabled).
# The form posts the checked flags as `enabled_features`; SuperAdmin::AccountsController replaces the
# account's whole flag set with them.
class AccountFeaturesField < Administrate::Field::Base
  def regular_features
    partitioned.first
  end

  def premium_features
    partitioned.last
  end

  # Enabled flags the form does not show (internal or deprecated ones). They are re-submitted as hidden
  # fields so saving the form keeps them on; flags for features Tuntas does not ship are left out and
  # therefore switched off.
  def preserved_features
    shown = (regular_features.keys + premium_features.keys).map(&:first)
    unavailable = SuperAdmin::AccountFeaturesHelper.unavailable_features
    data.select { |name, enabled| enabled && shown.exclude?(name) && unavailable.exclude?(name) }.keys
  end

  def enabled_count
    data.count { |_name, enabled| enabled }
  end

  def to_s
    data.select { |_name, enabled| enabled }.keys.join(', ')
  end

  private

  def partitioned
    @partitioned ||= SuperAdmin::AccountFeaturesHelper.partition_features(data)
  end
end
