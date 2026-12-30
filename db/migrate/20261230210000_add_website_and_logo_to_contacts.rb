# The organisations of the CRM get a website and a logo (Michael, 2026-12-30).
# Until now the website of an organisation had no field of its own: it was typed
# in `linkedin_url`, which the card only shows for people. Those addresses move.
class AddWebsiteAndLogoToContacts < ActiveRecord::Migration[8.1]
  def up
    add_column :contacts, :website_url, :string
    add_column :contacts, :logo_source, :string
    add_column :contacts, :logo_checked_at, :datetime

    execute <<~SQL.squish
      UPDATE contacts SET website_url = linkedin_url, linkedin_url = NULL
      WHERE kind = 'organisation' AND linkedin_url ~* '^https?://' AND linkedin_url !~* '^https?://([a-z0-9-]+[.])*linkedin[.]com'
    SQL
  end

  def down
    execute <<~SQL.squish
      UPDATE contacts SET linkedin_url = website_url
      WHERE kind = 'organisation' AND website_url IS NOT NULL AND linkedin_url IS NULL
    SQL
    remove_columns :contacts, :website_url, :logo_source, :logo_checked_at
  end
end
