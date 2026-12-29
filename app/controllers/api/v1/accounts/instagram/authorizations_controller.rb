class Api::V1::Accounts::Instagram::AuthorizationsController < Api::V1::Accounts::OauthAuthorizationController
  include InstagramConcern
  include Instagram::IntegrationHelper

  def create
    redirect_url = instagram_client.auth_code.authorize_url(
      {
        redirect_uri: "#{base_url}/instagram/callback",
        response_type: 'code',
        state: generate_instagram_token(Current.account.id, params[:return_to])
      }.merge(login_params)
    )
    if redirect_url
      render json: { success: true, url: redirect_url }
    else
      render json: { success: false }, status: :unprocessable_entity
    end
  end

  private

  def login_params
    # The configuration carries the permissions, so unified login takes no scope.
    # https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-unified-login/get-started
    return { config_id: Instagram::GraphApi.configuration_id, override_default_response_type: true } if Instagram::GraphApi.unified_login?

    # https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/business-login#step-1--get-authorization
    { scope: REQUIRED_SCOPES.join(','), enable_fb_login: '0', force_authentication: '1' }
  end
end
