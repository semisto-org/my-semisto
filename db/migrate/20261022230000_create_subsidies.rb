# Audit comptable (priorité 6, partie 2) — les SUBSIDES. Un subside, c'est une
# décision d'un pouvoir subsidiant (Région, commune, fondation) : un montant
# accordé pour une période, versé par tranches, à justifier avant une date par
# des dépenses. Les tranches sont des recettes (rubrique « subsides »), les
# dépenses justifiées sont des dépenses : on les relie au subside, on ne
# recopie rien.
class CreateSubsidies < ActiveRecord::Migration[8.1]
  def change
    create_table :subsidies do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.references :funder, foreign_key: { to_table: :contacts }
      t.string :funder_name, null: false, default: ""
      t.string :title, null: false
      t.string :reference, null: false, default: ""
      t.references :project, foreign_key: true
      t.references :pole, foreign_key: true
      t.string :status, null: false, default: "granted"
      t.bigint :granted_cents, null: false, default: 0
      t.date :decided_on
      t.date :period_starts_on
      t.date :period_ends_on
      t.date :report_due_on
      t.date :reported_on
      t.text :notes, null: false, default: ""
      t.timestamps
    end
    add_check_constraint :subsidies, "status IN ('requested', 'granted', 'refused', 'closed')", name: "subsidies_status_check"
    add_check_constraint :subsidies, "granted_cents >= 0", name: "subsidies_granted_check"

    add_reference :revenues, :subsidy, foreign_key: true
    add_reference :expenses, :subsidy, foreign_key: true
  end
end
