# Audit comptable (priorité 8) — les DÉFRAIEMENTS FORFAITAIRES de volontaires
# (loi du 3 juillet 2005) : qui, quel jour, combien de jours, quel montant. Chaque
# défraiement porte la dépense qui le paie, rapprochable du virement.
class CreateVolunteerAllowances < ActiveRecord::Migration[8.1]
  def change
    create_table :volunteer_allowances do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.string :volunteer_name
      t.string :volunteer_email
      t.date :on, null: false
      t.integer :days, null: false, default: 1
      t.bigint :amount_cents, null: false
      t.boolean :special_category, null: false, default: false
      t.text :purpose
      t.references :expense, foreign_key: { on_delete: :nullify }
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_check_constraint :volunteer_allowances, "user_id IS NOT NULL OR volunteer_name IS NOT NULL", name: "volunteer_allowances_a_un_volontaire"
    add_check_constraint :volunteer_allowances, "days > 0 AND amount_cents > 0", name: "volunteer_allowances_positifs"
  end
end
