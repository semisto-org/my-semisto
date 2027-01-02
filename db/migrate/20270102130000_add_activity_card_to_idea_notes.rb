# An idea of the Academy notebook becomes a card that prepares an activity: seven
# answers (venue, period, audience and takeaways in ActionText, programme,
# facilitators, price), someone who carries it, and a stage. The sessions created
# from it keep the link, and the card stays.
class AddActivityCardToIdeaNotes < ActiveRecord::Migration[8.1]
  def change
    change_table :idea_notes, bulk: true do |t|
      t.string :stage, default: "reserve", null: false
      t.string :theme
      t.string :period, default: "", null: false
      t.string :facilitators_note, default: "", null: false
      t.integer :duration_days, default: 1, null: false
      t.integer :max_participants
      t.jsonb :program, default: [], null: false
      t.jsonb :facilitator_ids, default: [], null: false
      t.jsonb :price_estimate
      t.references :owner, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :training_type, foreign_key: { on_delete: :nullify }
      t.references :training_location, foreign_key: { on_delete: :nullify }
      t.index [ :hub_id, :stage ]
    end

    add_reference :projects, :idea_note, foreign_key: { on_delete: :nullify }
  end
end
