# LA CONTRIBUTION DES PÔLES AU POT COMMUN (2026-10-07, décision Michael).
#
# Chaque pôle reverse une part de ce qu'il gagne au « pot commun » de l'ASBL ;
# le reste va à son propre pot. Deux tables :
#
#   • `contribution_rules` — LA RÈGLE d'un pôle : une base (aujourd'hui le
#     bénéfice net d'une activité), un taux, une date d'effet. On n'édite pas
#     une règle, on en pose une nouvelle à une date nouvelle : l'historique dit
#     quelle règle valait pour quelle activité.
#   • `contribution_closings` — LA CLÔTURE du bilan d'une activité : le geste
#     qui fige le bénéfice net et son partage entre les pots. Un instantané,
#     pas un calcul : une dépense saisie après la clôture ne déplace pas un
#     euro déjà compté dans un pot. Une seule clôture par projet ; rouvrir la
#     supprime.
#
# La règle Academy (50 % du bénéfice net au pot commun) est posée ici pour
# chaque hub qui a un pôle Academy, en vigueur pour les activités dont la
# première séance tombe à partir du 8 octobre 2026.
class CreateContributionRulesAndClosings < ActiveRecord::Migration[8.1]
  def change
    create_table :contribution_rules do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :pole, null: false, foreign_key: true
      t.string :base, null: false, default: "net_profit"
      t.integer :rate_percent, null: false
      t.date :effective_from, null: false
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :contribution_rules, %i[pole_id effective_from], unique: true

    create_table :contribution_closings do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true, index: { unique: true }
      t.references :pole, null: false, foreign_key: true
      t.references :contribution_rule, null: false, foreign_key: true
      t.references :closed_by, null: false, foreign_key: { to_table: :users }
      t.datetime :closed_at, null: false
      t.integer :rate_percent, null: false
      t.bigint :net_cents, null: false
      t.bigint :common_pot_cents, null: false
      t.bigint :pole_pot_cents, null: false
      t.timestamps
    end

    reversible do |dir|
      dir.up do
        execute <<~SQL
          INSERT INTO contribution_rules (hub_id, pole_id, base, rate_percent, effective_from, created_at, updated_at)
          SELECT hub_id, id, 'net_profit', 50, DATE '2026-10-08', NOW(), NOW()
          FROM poles WHERE canonical_key = 'academy'
        SQL
      end
    end
  end
end
