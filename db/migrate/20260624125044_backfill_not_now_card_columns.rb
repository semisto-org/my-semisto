# Card tables created before Not Now became a default column have no Not Now rail.
# Backfill one per existing table (idempotent: skips tables that already have it).
class BackfillNotNowCardColumns < ActiveRecord::Migration[8.1]
  def up
    Recording.where(recordable_type: "CardTable").find_each do |table|
      cols = table.children.where(recordable_type: "CardColumn")
      next if cols.any? { |c| c.recordable&.kind == "not_now" }

      done = cols.detect { |c| c.recordable&.kind == "done" }
      position = done ? done.position : cols.size
      done&.update_column(:position, done.position + 1) # Not Now lands before Done

      Recording.compose!(
        bucket: table.bucket, creator: table.creator, parent: table,
        recordable: CardColumn.new(kind: "not_now"),
        title: I18n.t("card_columns.kinds.not_now"), position: position
      )
    end
  end

  def down
    Recording.where(recordable_type: "CardColumn").find_each do |col|
      next unless col.recordable&.kind == "not_now"
      col.destroy if col.children.where(recordable_type: "Card").none?
    end
  end
end
