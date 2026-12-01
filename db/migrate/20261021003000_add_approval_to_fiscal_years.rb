# Approbation des comptes (audit comptable 2026-10-20, priorité 4, suite). Le
# CSA demande que l'assemblée générale approuve les comptes annuels dans les six
# mois de la clôture de l'exercice, qu'elle vote la décharge des
# administrateurs, puis que les comptes soient déposés au greffe du tribunal de
# l'entreprise dans les trente jours de leur approbation. L'exercice garde
# l'AG qui l'a approuvé, la décharge et la date du dépôt.
class AddApprovalToFiscalYears < ActiveRecord::Migration[8.1]
  def change
    add_reference :fiscal_years, :approved_by_assembly, foreign_key: { to_table: :general_assemblies }
    add_column :fiscal_years, :discharge_granted, :boolean, null: false, default: false
    add_column :fiscal_years, :filed_on, :date
  end
end
