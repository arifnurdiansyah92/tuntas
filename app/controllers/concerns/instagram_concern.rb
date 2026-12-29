module InstagramConcern
  extend ActiveSupport::Concern

  def instagram_client
    return unified_login_client if Instagram::GraphApi.unified_login?

    ::OAuth2::Client.new(
      client_id,
      client_secret,
      {
        site: 'https://api.instagram.com',
        authorize_url: 'https://api.instagram.com/oauth/authorize',
        token_url: 'https://api.instagram.com/oauth/access_token',
        auth_scheme: :request_body,
        token_method: :post
      }
    )
  end

  private

  # The app ID and secret are the Meta app's own (App settings > Basic), not the Instagram app's.
  def unified_login_client
    ::OAuth2::Client.new(
      client_id,
      client_secret,
      {
        site: 'https://graph.facebook.com',
        authorize_url: "https://www.facebook.com/#{Instagram::GraphApi::UNIFIED_LOGIN_VERSION}/dialog/oauth",
        token_url: "#{Instagram::GraphApi.base_url}/oauth/access_token",
        auth_scheme: :request_body,
        token_method: :get
      }
    )
  end

  def client_id
    GlobalConfigService.load('INSTAGRAM_APP_ID', nil)
  end

  def client_secret
    GlobalConfigService.load('INSTAGRAM_APP_SECRET', nil)
  end

  def exchange_for_long_lived_token(short_lived_token)
    endpoint = 'https://graph.instagram.com/access_token'
    params = {
      grant_type: 'ig_exchange_token',
      client_secret: client_secret,
      access_token: short_lived_token,
      client_id: client_id
    }

    make_api_request(endpoint, params, 'Failed to exchange token')
  end

  def fetch_instagram_user_details(access_token)
    endpoint = 'https://graph.instagram.com/v22.0/me'
    params = {
      fields: 'id,username,user_id,name,profile_picture_url,account_type',
      access_token: access_token
    }

    make_api_request(endpoint, params, 'Failed to fetch Instagram user details')
  end

  # Unified login: the token belongs to a system user, and the person picks the Instagram accounts it may use.
  def fetch_assigned_instagram_accounts(access_token)
    endpoint = "#{Instagram::GraphApi.base_url}/me/assigned_instagram_accounts"
    params = { fields: 'id,username', access_token: access_token }

    accounts = make_api_request(endpoint, params, 'Failed to fetch Instagram accounts')['data']
    accounts.map { |instagram_account| { 'user_id' => instagram_account['id'], 'username' => instagram_account['username'] } }
  end

  def make_api_request(endpoint, params, error_prefix)
    response = HTTParty.get(
      endpoint,
      query: params,
      headers: { 'Accept' => 'application/json' }
    )

    unless response.success?
      Rails.logger.error "#{error_prefix}. Status: #{response.code}, Body: #{response.body}"
      raise "#{error_prefix}: #{response.body}"
    end

    begin
      JSON.parse(response.body)
    rescue JSON::ParserError => e
      TuntasExceptionTracker.new(e).capture_exception
      Rails.logger.error "Invalid JSON response: #{response.body}"
      raise e
    end
  end

  def base_url
    ENV.fetch('FRONTEND_URL', 'http://localhost:3000')
  end
end
