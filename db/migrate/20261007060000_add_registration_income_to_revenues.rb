# Bilan Academy (2026-10-07) — une recette compta peut MATÉRIALISER des
# inscriptions déjà comptées dans Academy par leurs paiements : la recette créée
# en encaissant une inscription (`Transaction#reconcile_with_payment!`), celle de
# `StripeLedger`, mais aussi les factures legacy d'inscription et les recettes
# globales « N inscriptions via Punchpass ». Rattachées au projet, elles étaient
# comptées une seconde fois en « autres recettes » du bilan (54 800 € sur le CFC
# 2025-2026). Le drapeau les en écarte, sans toucher à leur ventilation, qui
# reste la vérité de la compta et de Financio.
class AddRegistrationIncomeToRevenues < ActiveRecord::Migration[8.1]
  def change
    add_column :revenues, :registration_income, :boolean, default: false, null: false
  end
end
