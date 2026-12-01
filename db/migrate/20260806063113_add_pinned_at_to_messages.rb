class AddPinnedAtToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :pinned_at, :datetime
  end
end
