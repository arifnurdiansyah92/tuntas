require 'administrate/field/base'

# Super admin editor for an account's per-feature Captain model overrides (data: Account#captain_models).
# The show page lists the effective routing of every LLM feature; the form offers one selector per
# feature, where the blank choice keeps the feature on its installation setting or built-in default.
class CaptainModelOverridesField < Administrate::Field::Base
  def feature_groups
    { 'customer_features' => Llm::Models.feature_keys, 'internal_features' => Llm::Models.internal_feature_keys }
  end

  def feature_label(feature)
    I18n.t("super_admin.captain_model_overrides.features.#{feature}", default: feature.to_s.humanize)
  end

  def route(feature)
    Llm::FeatureRouter.resolve(feature: feature, account: resource)
  end

  def model_options(feature)
    Llm::Models.models_for(feature).map { |model| [model_label(model), model] }
  end

  def selected_model(feature)
    data.to_h.with_indifferent_access[feature]
  end

  def blank_option_label(feature)
    default = Llm::FeatureRouter.resolve_default(feature: feature, account: resource)
    key = default[:source] == :installation_override ? 'use_installation_model' : 'use_default'
    I18n.t("super_admin.captain_model_overrides.form.#{key}", model: model_label(default[:model]), model_id: default[:model])
  end

  def model_label(model)
    Llm::Models.model_config(model)&.dig('display_name') || model
  end

  def provider_label(provider)
    Llm::Models.providers.dig(provider.to_s, 'display_name') || provider
  end

  def source_label(source)
    I18n.t("super_admin.captain_model_overrides.sources.#{source}")
  end

  def to_s
    data.to_h.map { |feature, model| "#{feature}: #{model}" }.join(', ')
  end
end
