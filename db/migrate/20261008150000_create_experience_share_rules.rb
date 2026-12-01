# Semisto Experience (2026-10-08) — étape 7 : LA RÉPARTITION DATÉE du bénéfice
# net d'une session Experience, en trois parts : le formateur, le pot du pôle
# (Academy) et le pot d'un projet (le jardin-forêt pédagogique « Jardins
# d'ici »). Rien ne va au pot commun. Une répartition ne se corrige pas, elle
# se remplace à une nouvelle date ; c'est la date de la session qui choisit.
#
# La clôture du bilan d'une session Experience fige ses trois parts : la
# clôture porte donc aussi la part du formateur, celle du pot de projet et le
# projet qui la reçoit. Chaque projet a ainsi son pot, lu comme la somme des
# clôtures qui le désignent (aucun solde stocké).
class CreateExperienceShareRules < ActiveRecord::Migration[8.1]
  def change
    create_table :experience_share_rules do |t|
      t.references :hub, null: false, foreign_key: true
      t.date :effective_from, null: false
      t.integer :trainer_percent, null: false
      t.integer :pole_percent, null: false
      t.integer :project_percent, null: false
      t.references :pot_project, foreign_key: { to_table: :projects }
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :experience_share_rules, %i[hub_id effective_from], unique: true

    change_column_null :contribution_closings, :contribution_rule_id, true
    add_reference :contribution_closings, :experience_share_rule, foreign_key: true
    add_reference :contribution_closings, :pot_project, foreign_key: { to_table: :projects }
    add_column :contribution_closings, :project_pot_cents, :bigint, null: false, default: 0
    add_column :contribution_closings, :trainer_cents, :bigint, null: false, default: 0
    add_column :contribution_closings, :reimbursed_expenses_cents, :bigint, null: false, default: 0
  end
end
