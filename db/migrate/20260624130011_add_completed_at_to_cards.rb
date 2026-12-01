# Done-column pages group cards by completion date (Basecamp). Track when a card
# entered a Done-kind column. Backfill existing Done cards from their move time.
class AddCompletedAtToCards < ActiveRecord::Migration[8.1]
  def up
    add_column :cards, :completed_at, :datetime
    Card.reset_column_information
    Recording.where(recordable_type: "Card").includes(:recordable).find_each do |rec|
      col = rec.parent&.recordable
      next unless col.is_a?(CardColumn) && col.done?
      rec.recordable.update_column(:completed_at, rec.updated_at)
    end
  end

  def down
    remove_column :cards, :completed_at
  end
end
