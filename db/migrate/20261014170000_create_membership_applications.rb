# Adhésion en autonomie (2026-10-14) — LA DEMANDE D'ADHÉSION d'une personne
# inconnue, depuis la page publique `/adherer/:hub`.
#
# Pourquoi une table et pas directement une adhésion : l'adhésion EST le gate de
# My Semisto (`Member#asbl_member?`). La créer au dépôt du formulaire ouvrirait le
# portail à qui n'a rien payé, et tout robot qui remplit le formulaire
# deviendrait membre. La demande porte donc ce qu'on sait AVANT le paiement (nom,
# e-mail, montant choisi) ; c'est elle que le Payment règle, et l'adhésion, la
# cotisation et l'e-mail de bienvenue naissent au paiement confirmé.
class CreateMembershipApplications < ActiveRecord::Migration[8.1]
  def change
    create_table :membership_applications do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.string :name, null: false
      t.string :email, null: false
      t.string :level, null: false, default: "graine"
      t.integer :amount_cents, null: false
      t.string :status, null: false, default: "pending"
      t.datetime :consented_at
      t.references :member_enrollment, foreign_key: true
      t.references :membership_fee, foreign_key: true
      t.datetime :completed_at
      t.timestamps
    end
    add_index :membership_applications, [ :hub_id, :status ]
  end
end
