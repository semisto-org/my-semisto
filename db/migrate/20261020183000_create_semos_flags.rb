# Semos — le contrôle nocturne (epic #826, D7, P14, P55, ISC-1610).
#
# Un SIGNALEMENT dit qu'une ligne d'heures « Semos » sort de ce qu'une règle
# fixe tient pour plausible (plus de 12 h dans la journée, plus de 60 h dans la
# semaine, la même ligne deux fois), ou que la chaîne du registre est rompue.
# Tant qu'il attend, la ligne n'est pas créditée ; le groupe de pilotage la
# valide (créditée la nuit suivante) ou l'écarte, avec un mot à la personne.
# Hors spine comme le reste des Semos.
class CreateSemosFlags < ActiveRecord::Migration[8.1]
  def change
    create_table :semos_flags do |t|
      t.references :hub, null: false, foreign_key: true, index: false
      t.references :timesheet, foreign_key: { on_delete: :nullify }
      t.references :user, foreign_key: true
      t.string :kind, null: false
      t.string :status, null: false, default: "pending"
      t.date :worked_on
      t.decimal :hours, precision: 5, scale: 2
      t.jsonb :data, null: false, default: {}
      t.text :review_note
      t.references :reviewed_by, foreign_key: { to_table: :users }
      t.datetime :reviewed_at
      t.timestamps
    end
    add_index :semos_flags, %i[timesheet_id kind], unique: true, where: "timesheet_id IS NOT NULL"
    add_index :semos_flags, :hub_id, unique: true, where: "kind = 'chain_broken' AND status = 'pending'",
                                     name: "index_semos_flags_one_open_chain_alert"
    add_index :semos_flags, %i[hub_id status]
  end
end
