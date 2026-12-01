class AddCommentsClosedAtToRecordings < ActiveRecord::Migration[8.1]
  def change
    add_column :recordings, :comments_closed_at, :datetime
  end
end
