# Semisto Experience (2026-10-08) — étape 5 : LES FRAIS ENCODÉS PAR LE FORMATEUR.
#
# `paid_by` est un texte libre : on ne sait pas à qui rembourser. Une dépense
# porte désormais le CONTACT à rembourser (`beneficiary_contact`), et, quand le
# formateur Experience l'a encodée lui-même depuis My Semisto, son formateur
# (`experience_trainer`) et le drapeau « non prévu » (un frais absent de sa
# proposition, que la convention l'oblige à signaler).
class AddExperienceFieldsToExpenses < ActiveRecord::Migration[8.1]
  def change
    add_reference :expenses, :beneficiary_contact, foreign_key: { to_table: :contacts, on_delete: :nullify }
    add_reference :expenses, :experience_trainer, foreign_key: { on_delete: :nullify }
    add_column :expenses, :experience_unplanned, :boolean, null: false, default: false
  end
end
