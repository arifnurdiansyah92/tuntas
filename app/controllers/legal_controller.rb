# Public legal pages of the installation (Meta app review needs them on the product's own domain).
class LegalController < ApplicationController
  layout 'legal'

  around_action :use_page_locale
  before_action :set_operator

  def privacy_policy; end

  def terms_of_service; end

  def data_deletion; end

  private

  # Written in Indonesian and English only; Indonesian is the default.
  def use_page_locale(&)
    I18n.with_locale(params[:locale] == 'en' ? :en : :id, &)
  end

  def set_operator
    config = GlobalConfig.get('BRAND_NAME', 'LOGO', 'LEGAL_ENTITY_NAME', 'LEGAL_CONTACT_EMAIL')
    @brand = config['BRAND_NAME']
    @logo = config['LOGO']
    @entity = config['LEGAL_ENTITY_NAME']
    @contact_email = config['LEGAL_CONTACT_EMAIL']
  end
end
