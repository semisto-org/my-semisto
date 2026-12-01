class CreateParticipants < ActiveRecord::Migration[8.1]
  def change
    create_table :participants do |t|
      t.references :contact, null: false, foreign_key: true
      t.references :participant_category, foreign_key: true
      t.string :status, null: false, default: "registered"
      t.string :source, null: false, default: "manual"
      t.jsonb :form_data, null: false, default: {}

      t.timestamps
    end
  end
end
