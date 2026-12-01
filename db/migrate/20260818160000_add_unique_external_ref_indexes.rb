# #676 (solde) — l'unicité du numéro Billit par hub (ISC-223) était posée au
# modèle le 2026-08-18 matin ; l'index DB attendait une vérification des
# doublons EN PROD. Faite le jour même par l'API paginée (le trou de
# pagination est fermé) : 27 external_ref côté dépenses, 0 côté recettes,
# zéro doublon — l'index peut naître. Partiel : les saisies manuelles sans
# référence (comptoir) ne portent pas de contrainte.
class AddUniqueExternalRefIndexes < ActiveRecord::Migration[8.1]
  def change
    # L'index non unique existant sur expenses couvrait la même recherche —
    # l'index unique le remplace, il sert les deux usages.
    remove_index :expenses, column: [ :hub_id, :external_ref ],
                 name: "index_expenses_on_hub_id_and_external_ref",
                 where: "((external_ref)::text <> ''::text)"
    add_index :expenses, [ :hub_id, :external_ref ], unique: true,
              where: "external_ref IS NOT NULL AND external_ref <> ''",
              name: "index_expenses_unique_external_ref_per_hub"
    add_index :revenues, [ :hub_id, :external_ref ], unique: true,
              where: "external_ref IS NOT NULL AND external_ref <> ''",
              name: "index_revenues_unique_external_ref_per_hub"
  end
end
