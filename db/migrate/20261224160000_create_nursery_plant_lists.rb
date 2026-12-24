# The nursery's plant list shown to paying ASBL members (Michael, 2026-12-24).
# One row per publication: the latest one is shown, the older ones are kept.
class CreateNurseryPlantLists < ActiveRecord::Migration[8.1]
  def change
    create_table :nursery_plant_lists do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.date :published_on, null: false
      t.string :contact_email, null: false
      t.references :contact_member, foreign_key: { to_table: :members, on_delete: :nullify }
      t.jsonb :sections, null: false, default: []
      t.timestamps
    end
  end
end
