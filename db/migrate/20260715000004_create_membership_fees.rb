# Epic #355 — Phase 1. Une cotisation datée d'un membre (période couverte, montant,
# origine, statut de paiement). `source` distingue payée en ligne/manuellement d'une
# adhésion offerte (promotion admin ou opt-in Academy). `participant_id` optionnel :
# renseigné quand l'adhésion découle d'une inscription Academy (P4). Patron référentiel
# hub-scopé (montants en cents, pas un recordable, exclu de l'API polymorphe).
class CreateMembershipFees < ActiveRecord::Migration[8.1]
  def change
    create_table :membership_fees do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member_enrollment, null: false, foreign_key: true
      t.references :participant, null: true, foreign_key: true # adhésion via Academy (P4)
      t.date   :starts_on, null: false
      t.date   :ends_on, null: false
      t.bigint :amount_cents, null: false, default: 0
      t.string :source, null: false # paid_online | paid_manual | offered_activity | offered_manual
      t.string :status, null: false, default: "pending" # pending | paid
      t.datetime :paid_at
      t.timestamps
    end
    add_index :membership_fees, [ :member_enrollment_id, :status ]
    add_index :membership_fees, [ :hub_id, :status ]
  end
end
