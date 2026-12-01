# Epic #355 — Phase 1. Journal des changements de type d'un enrollment : une ligne à
# la création (type initial) et à chaque changement (ex. adhérent→effectif acté à une
# AG). Permet de répondre « était effectif à telle date » (accès aux docs d'AG, P6).
class CreateMembershipTypeChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :membership_type_changes do |t|
      t.references :member_enrollment, null: false, foreign_key: true
      t.string :membership_type, null: false
      t.date   :effective_on, null: false
      t.timestamps
    end
    add_index :membership_type_changes, [ :member_enrollment_id, :effective_on ]
  end
end
