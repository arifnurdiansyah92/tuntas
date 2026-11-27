module SuperAdmin::FeaturesHelper
  def self.available_features
    YAML.load(ERB.new(Rails.root.join('app/helpers/super_admin/features.yml').read).result).with_indifferent_access
  end

  def self.plan_details
    if TuntasApp.enterprise?
      'Enterprise edition: every feature is included, with no agent seat limits. Turn features on per account under Accounts.'
    else
      'Community edition (<code>DISABLE_ENTERPRISE</code> is set): premium features are turned off.'
    end
  end
end
