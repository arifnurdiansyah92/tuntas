# Which Meta setup the installation's Instagram app uses.
#
# Meta apps created since late 2026 only offer "Unified login": people log in through a Facebook Login for Business
# configuration, and the resulting system-user token works on graph.facebook.com only. Older apps keep "Instagram login"
# and graph.instagram.com. An installation has one Instagram app, so the configuration ID decides for every channel.
# https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-unified-login
class Instagram::GraphApi
  UNIFIED_LOGIN_VERSION = 'v27.0'.freeze

  def self.configuration_id
    GlobalConfigService.load('INSTAGRAM_CONFIGURATION_ID', nil)
  end

  def self.unified_login?
    configuration_id.present?
  end

  def self.base_url
    return "https://graph.facebook.com/#{UNIFIED_LOGIN_VERSION}" if unified_login?

    "https://graph.instagram.com/#{GlobalConfigService.load('INSTAGRAM_API_VERSION', 'v22.0')}"
  end
end
