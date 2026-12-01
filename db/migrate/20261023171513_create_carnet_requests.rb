# 2026-10-23 — Carnets, phase 2 : les DEMANDES de sujets. Un membre demande un
# carnet sur un sujet ; les autres votent pour. Les admins la marquent réalisée
# (par un carnet en ligne) ou la closent.
class CreateCarnetRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :carnet_requests do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member, foreign_key: true
      t.string :title, null: false
      # open · fulfilled (réalisée, `carnet_id`) · closed
      t.string :status, null: false, default: "open"
      t.references :carnet, foreign_key: { on_delete: :nullify }
      t.datetime :resolved_at
      t.timestamps
    end
    add_index :carnet_requests, %i[hub_id status]

    create_table :carnet_request_votes do |t|
      t.references :carnet_request, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.datetime :created_at, null: false
    end
    add_index :carnet_request_votes, %i[carnet_request_id member_id], unique: true
  end
end
