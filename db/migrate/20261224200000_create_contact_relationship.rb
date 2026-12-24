# Contacts becomes the team's internal CRM (Michael, 2026-12-24, lot 1): what
# was said with someone, who follows them, their role in an organisation and
# the next thing to do with them.
class CreateContactRelationship < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_interactions do |t|
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      # call, meeting, email, visit or note.
      t.string :kind, null: false, default: "note"
      t.datetime :occurred_at, null: false
      t.timestamps
      t.index %i[contact_id occurred_at]
    end

    create_table :contact_tasks do |t|
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      # A task of a project or of the collective, or a reminder to oneself.
      t.references :recording, foreign_key: { on_delete: :cascade }
      t.references :personal_reminder, foreign_key: { on_delete: :cascade }
      t.timestamps
      t.check_constraint "num_nonnulls(recording_id, personal_reminder_id) = 1", name: "contact_tasks_one_task"
    end

    # The colleague who follows the relationship.
    add_reference :contacts, :referent, foreign_key: { to_table: :users, on_delete: :nullify }
    # What the person does in the organisation (« Directrice », « Échevin »).
    add_column :contact_links, :role, :string
  end
end
