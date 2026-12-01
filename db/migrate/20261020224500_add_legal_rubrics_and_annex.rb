# États légaux (audit comptable 2026-10-20, priorité 3). Les comptes annuels
# d'une petite ASBL suivent le modèle de l'arrêté royal du 29 avril 2019 :
# recettes en quatre rubriques (cotisations, dons et legs, subsides, autres
# recettes), dépenses en quatre (marchandises, services et biens divers,
# rémunérations, autres dépenses), puis une annexe (règles d'évaluation, état
# du patrimoine, droits et engagements).
#
# Les dépenses tirent leur rubrique de leur `expense_type` ; les recettes n'ont
# qu'une catégorie libre, d'où la colonne, devinée ici depuis la catégorie et
# corrigeable pièce par pièce. L'annexe vit sur l'exercice et se fige avec lui.
class AddLegalRubricsAndAnnex < ActiveRecord::Migration[8.1]
  def up
    add_column :revenues, :legal_rubric, :string, null: false, default: "autres"
    add_check_constraint :revenues, "legal_rubric IN ('cotisations', 'dons_legs', 'subsides', 'autres')",
      name: "revenues_legal_rubric_known"
    execute <<~SQL
      UPDATE revenues SET legal_rubric = CASE
        WHEN category ~* 'cotis' THEN 'cotisations'
        WHEN category ~* '(^|[^a-z])dons?([^a-z]|$)|legs|m[ée]c[ée]nat|libéralit' THEN 'dons_legs'
        WHEN category ~* 'subsid|subvention' THEN 'subsides'
        ELSE 'autres' END
    SQL
    add_column :fiscal_years, :annex, :jsonb, null: false, default: {}
  end

  def down
    remove_column :fiscal_years, :annex
    remove_check_constraint :revenues, name: "revenues_legal_rubric_known"
    remove_column :revenues, :legal_rubric
  end
end
