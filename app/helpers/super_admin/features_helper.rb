module SuperAdmin::FeaturesHelper
  def self.available_features
    YAML.load(ERB.new(Rails.root.join('app/helpers/super_admin/features.yml').read).result).with_indifferent_access
  end

  # Name of a settings page as its feature card shows it (features.yml config_key), e.g. 'captain' => 'Tuntas AI'.
  def self.config_display_name(config_key)
    feature = available_features.values.find { |attributes| attributes[:config_key] == config_key }
    feature&.dig(:name) || config_key.to_s.titleize
  end
end
