# CRM lot 2 (Michael, 2026-12-24): what comes in to the collective, from the
# first contact to the offer won or lost. Design Labs requests stay in Terranova.
class CreateContactRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_requests do |t|
      t.references :hub, null: false, foreign_key: { on_delete: :cascade }
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.references :pole, foreign_key: { on_delete: :nullify }
      t.references :owner, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :creator, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :title, null: false
      t.string :origin, null: false, default: "other"
      t.string :status, null: false, default: "new"
      t.integer :amount_cents
      t.datetime :offer_sent_at
      t.datetime :news_at
      t.date :follow_up_on
      t.datetime :reminded_at
      t.datetime :closed_at
      t.string :loss_reason
      t.timestamps
    end
    add_index :contact_requests, [ :hub_id, :status ]

    create_table :contact_request_interests do |t|
      t.references :contact_request, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
    add_index :contact_request_interests, [ :contact_request_id, :user_id ], unique: true, name: "index_contact_request_interests_unique"

    add_reference :contact_interactions, :contact_request, foreign_key: { on_delete: :nullify }
  end
end
