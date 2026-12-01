class AddCrmFieldsToContacts < ActiveRecord::Migration[8.1]
  def change
    add_column :contacts, :linkedin_url, :string
    add_column :contacts, :region, :string
  end
end
