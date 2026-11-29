class AddIdentitySourceToContactInboxes < ActiveRecord::Migration[7.2]
  def change
    # How the website widget learned who the visitor in this session is (see ContactInbox::IDENTITY_SOURCES).
    add_column :contact_inboxes, :identity_source, :string
  end
end
