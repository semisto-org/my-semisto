class AddUrlToTools < ActiveRecord::Migration[8.1]
  def change
    add_column :tools, :url, :string
  end
end
