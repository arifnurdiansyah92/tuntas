# SAML-provisioned users sign in through their identity provider (which hands back an sso_auth_token),
# never with a password.
module SamlPasswordLoginGuard
  private

  def reject_saml_user_password_login
    return if params[:email].blank? || params[:sso_auth_token].present?
    return unless User.from_email(params[:email].strip.downcase)&.provider == 'saml'

    render_error(:unauthorized, I18n.t('messages.login_saml_user'))
  end
end
