# 2026-10-28 — la marketplace, étape 2 : la modération. Des modérateurs par hub,
# le motif d'un retrait, et la récompense de 0,1 Semos par annonce validée.
class AddModerationToMarketplace < ActiveRecord::Migration[8.1]
  def change
    create_table :marketplace_moderators do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.timestamps
    end
    add_index :marketplace_moderators, %i[hub_id member_id], unique: true

    add_reference :marketplace_listings, :validated_by, foreign_key: { to_table: :members }, null: true
    add_reference :marketplace_listings, :withdrawn_by, foreign_key: { to_table: :members }, null: true
    add_column :marketplace_listings, :withdrawn_at, :datetime
    add_column :marketplace_listings, :withdrawal_reason, :text

    create_table :marketplace_rewards do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.references :marketplace_listing, null: false, foreign_key: true, index: { unique: true }
      t.integer :amount_cents, null: false
      t.string :status, null: false, default: "pending"
      t.references :semos_entry, foreign_key: true, null: true
      t.datetime :paid_at
      t.timestamps
    end
    add_index :marketplace_rewards, %i[hub_id status]
    add_check_constraint :marketplace_rewards, "amount_cents > 0", name: "marketplace_rewards_amount_positive"
  end
end
