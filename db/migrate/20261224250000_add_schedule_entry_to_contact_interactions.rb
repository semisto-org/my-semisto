# CRM lot 4 (Michael, 2026-12-24): a meeting where a contact was cited can be
# attached to their card in one click. The trace keeps the meeting it came
# from, so the same meeting is never attached twice to the same card.
class AddScheduleEntryToContactInteractions < ActiveRecord::Migration[8.1]
  def change
    add_reference :contact_interactions, :schedule_entry, foreign_key: { on_delete: :nullify }, index: false
    add_index :contact_interactions, [ :contact_id, :schedule_entry_id ], unique: true, where: "schedule_entry_id IS NOT NULL"
  end
end
