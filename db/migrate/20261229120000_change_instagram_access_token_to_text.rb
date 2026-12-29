# System-user tokens (Meta's unified login) exceed the 255 characters ApplicationRecord allows in a string column.
class ChangeInstagramAccessTokenToText < ActiveRecord::Migration[7.2]
  def up
    change_column :channel_instagram, :access_token, :text, null: false
  end

  def down
    change_column :channel_instagram, :access_token, :string, null: false
  end
end
