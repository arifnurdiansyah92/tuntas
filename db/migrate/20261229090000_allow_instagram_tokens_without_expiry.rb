# System-user tokens (Meta's unified login) can be set to never expire.
class AllowInstagramTokensWithoutExpiry < ActiveRecord::Migration[7.2]
  def change
    change_column_null :channel_instagram, :expires_at, true
  end
end
