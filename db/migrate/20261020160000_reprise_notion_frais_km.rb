# Reprise de l'historique Notion des frais km (2026-10-20). Deux faits de
# l'historique que le modèle de #372 ne savait pas porter :
#   • des kilomètres DÉCIMAUX (KM-23 : 95,5 km ; KM-34 : 170,6 km) — arrondir
#     changerait le montant remboursé, que l'on doit retrouver au centime ;
#   • des demandeurs SANS COMPTE dans le hub (formatrices, bénévoles passés) :
#     la note garde leur nom et leur e-mail, sans ouvrir d'accès à personne.
class RepriseNotionFraisKm < ActiveRecord::Migration[8.1]
  def up
    change_column :mileage_claims, :kilometers, :decimal, precision: 8, scale: 1, null: false
    change_column_null :mileage_claims, :user_id, true
    add_column :mileage_claims, :external_requester_name, :string
    add_column :mileage_claims, :external_requester_email, :string
    add_check_constraint :mileage_claims, "user_id IS NOT NULL OR external_requester_name IS NOT NULL",
                         name: "mileage_claims_a_un_demandeur"
  end

  def down
    remove_check_constraint :mileage_claims, name: "mileage_claims_a_un_demandeur"
    remove_column :mileage_claims, :external_requester_email
    remove_column :mileage_claims, :external_requester_name
    change_column_null :mileage_claims, :user_id, false
    change_column :mileage_claims, :kilometers, :integer, null: false
  end
end
