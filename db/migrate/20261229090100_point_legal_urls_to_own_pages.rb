# The former defaults pointed to pages that never existed. Installations that set their own URLs keep them.
class PointLegalUrlsToOwnPages < ActiveRecord::Migration[7.2]
  FORMER_DEFAULTS = {
    'TERMS_URL' => ['https://tuntas.id/terms-of-service', '/terms-of-service'],
    'PRIVACY_URL' => ['https://tuntas.id/privacy-policy', '/privacy-policy']
  }.freeze

  def up
    FORMER_DEFAULTS.each do |name, (former_url, page_path)|
      config = InstallationConfig.find_by(name: name)
      config.update!(value: page_path) if config&.value == former_url
    end
  end
end
