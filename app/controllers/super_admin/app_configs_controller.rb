class SuperAdmin::AppConfigsController < SuperAdmin::ApplicationController
  GENERAL_CONFIGS = %w[ENABLE_ACCOUNT_SIGNUP FIREBASE_PROJECT_ID FIREBASE_CREDENTIALS WEBHOOK_TIMEOUT MAXIMUM_FILE_UPLOAD_SIZE
                       WIDGET_TOKEN_EXPIRY].freeze
  META_INCIDENT_CONFIGS = %w[DISABLE_META_INBOX_CREATION DISABLE_META_MESSAGE_SENDING].freeze
  CONFIG_MAPPING = {
    'facebook' => %w[FB_APP_ID FB_VERIFY_TOKEN FB_APP_SECRET IG_VERIFY_TOKEN FACEBOOK_API_VERSION ENABLE_MESSENGER_CHANNEL_HUMAN_AGENT],
    'shopify' => %w[SHOPIFY_CLIENT_ID SHOPIFY_CLIENT_SECRET],
    'microsoft' => %w[AZURE_APP_ID AZURE_APP_SECRET],
    'email' => %w[MAILER_INBOUND_EMAIL_DOMAIN ACCOUNT_EMAILS_LIMIT ACCOUNT_EMAILS_PLAN_LIMITS],
    'linear' => %w[LINEAR_CLIENT_ID LINEAR_CLIENT_SECRET],
    'slack' => %w[SLACK_CLIENT_ID SLACK_CLIENT_SECRET],
    'instagram' => %w[INSTAGRAM_APP_ID INSTAGRAM_APP_SECRET INSTAGRAM_CONFIGURATION_ID INSTAGRAM_VERIFY_TOKEN INSTAGRAM_API_VERSION
                      ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT],
    'tiktok' => %w[TIKTOK_APP_ID TIKTOK_APP_SECRET TIKTOK_API_VERSION],
    'whatsapp_embedded' => %w[WHATSAPP_APP_ID WHATSAPP_APP_SECRET WHATSAPP_CONFIGURATION_ID WHATSAPP_API_VERSION],
    'notion' => %w[NOTION_CLIENT_ID NOTION_CLIENT_SECRET],
    'google' => %w[GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET GOOGLE_OAUTH_REDIRECT_URI ENABLE_GOOGLE_OAUTH_LOGIN],
    # Shown as "Tuntas AI". Endpoint before the models: the connection check sits between them.
    'captain' => %w[CAPTAIN_OPEN_AI_API_KEY CAPTAIN_OPEN_AI_ENDPOINT CAPTAIN_OPEN_AI_MODEL CAPTAIN_EMBEDDING_MODEL
                    CAPTAIN_FIRECRAWL_API_KEY],
    'saml' => %w[ENABLE_SAML_SSO_LOGIN],
    'custom_branding' => %w[INSTALLATION_NAME LOGO_THUMBNAIL LOGO LOGO_DARK BRAND_NAME BRAND_URL WIDGET_BRAND_URL
                            TERMS_URL PRIVACY_URL LEGAL_ENTITY_NAME LEGAL_CONTACT_EMAIL DISPLAY_MANIFEST]
  }.freeze
  # Model fields that become dropdowns once the connection check lists the endpoint's models, with the label
  # of their empty (use the default) option.
  LLM_MODEL_FIELDS = {
    'CAPTAIN_OPEN_AI_MODEL' => "Default (each feature's built-in model)",
    'CAPTAIN_EMBEDDING_MODEL' => "Default (#{LlmConstants::DEFAULT_EMBEDDING_MODEL})"
  }.freeze

  before_action :set_config
  before_action :allowed_configs
  def show
    # ref: https://github.com/rubocop/rubocop/issues/7767
    # rubocop:disable Style/HashTransformValues
    @app_config = InstallationConfig.where(name: @allowed_configs)
                                    .pluck(:name, :serialized_value)
                                    .map { |name, serialized_value| [name, serialized_value['value']] }
                                    .to_h
    # rubocop:enable Style/HashTransformValues
    @installation_configs = ConfigLoader.new.general_configs.each_with_object({}) do |config_hash, result|
      result[config_hash['name']] = config_hash.except('name')
    end
  end

  def create
    errors = []
    params['app_config'].each do |key, value|
      next unless @allowed_configs.include?(key)

      i = InstallationConfig.where(name: key).first_or_create(value: value, locked: false)
      i.value = value
      errors.concat(i.errors.full_messages) unless i.save
    end

    if errors.any?
      redirect_to super_admin_app_config_path(config: @config), alert: errors.join(', ')
    else
      redirect_to super_admin_settings_path, flash: success_flash
    end
  end

  private

  def set_config
    @config = params[:config] || 'general'
    @config_title = SuperAdmin::FeaturesHelper.config_display_name(@config)
    @llm_model_fields = @config == 'captain' ? LLM_MODEL_FIELDS : {}
  end

  def allowed_configs
    general_configs = GENERAL_CONFIGS + (TuntasApp.tuntas_cloud? ? META_INCIDENT_CONFIGS : [])

    @allowed_configs = CONFIG_MAPPING.fetch(@config, general_configs)
  end

  def success_notice
    message = I18n.t('super_admin.app_configs.saved', name: I18n.t("super_admin.settings_pages.#{@config}", default: @config_title))
    return message unless restart_required_config_saved?

    I18n.t('super_admin.flash.restart_required', message: message.delete_suffix('.'))
  end

  def success_flash
    restart_required_config_saved? ? { success: success_notice } : { notice: success_notice }
  end

  def restart_required_config_saved?
    params.fetch('app_config', {}).keys.intersect?(InstallationConfig::RESTART_REQUIRED_CONFIG_KEYS)
  end
end

SuperAdmin::AppConfigsController.prepend_mod_with('SuperAdmin::AppConfigsController')
