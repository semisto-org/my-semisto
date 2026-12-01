class AddProfileToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :name, :string
    add_column :users, :locale, :string, null: false, default: "fr"
    add_column :users, :kind, :string, null: false, default: "human"
    add_column :users, :timezone, :string
  end
end
