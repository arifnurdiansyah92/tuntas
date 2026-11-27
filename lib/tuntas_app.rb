# frozen_string_literal: true

require 'pathname'

module TuntasApp
  def self.root
    Pathname.new(File.expand_path('..', __dir__))
  end

  def self.max_limit
    100_000
  end

  # Tuntas ships its premium features (SLA, audit logs, SAML SSO, custom roles, Captain) as
  # clean-room rewrites inside app/, so every installation runs as the enterprise edition with
  # all of them available — there is no license or pricing plan to unlock. Per-account feature
  # flags decide what each account uses. DISABLE_ENTERPRISE=true runs the community edition.
  def self.enterprise?
    !ActiveModel::Type::Boolean.new.cast(ENV.fetch('DISABLE_ENTERPRISE', false))
  end

  def self.tuntas_cloud?
    enterprise? && GlobalConfig.get_value('DEPLOYMENT_ENV') == 'cloud'
  end

  def self.self_hosted_enterprise?
    enterprise? && !tuntas_cloud?
  end

  def self.custom?
    @custom ||= root.join('custom').exist?
  end

  def self.help_center_root
    ENV.fetch('HELPCENTER_URL', nil) || ENV.fetch('FRONTEND_URL', nil)
  end

  # Overlay namespaces resolved by prepend_mod_with / include_mod_with. Upstream's enterprise/
  # overlay does not exist in this fork; premium code lives in app/ directly.
  def self.extensions
    custom? ? %w[custom] : %w[]
  end

  def self.advanced_search_allowed?
    enterprise? && ENV.fetch('OPENSEARCH_URL', nil).present?
  end

  def self.otel_enabled?
    otel_provider = InstallationConfig.find_by(name: 'OTEL_PROVIDER')&.value
    secret_key = InstallationConfig.find_by(name: 'LANGFUSE_SECRET_KEY')&.value

    otel_provider.present? && secret_key.present? && otel_provider == 'langfuse'
  end
end
