# Epic #355 (P6) — demandes « devenir membre effectif » : déposées depuis le profil
# My Semisto, décidées à l'AG (accepter/décliner dans Administratio Membres).
class CreateEffectifRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :effectif_requests do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member_enrollment, null: false, foreign_key: true
      t.string :status, null: false, default: "pending"
      t.text :motivation
      t.date :decided_on
      t.timestamps
    end
    add_index :effectif_requests, [ :member_enrollment_id, :status ]
  end
end
