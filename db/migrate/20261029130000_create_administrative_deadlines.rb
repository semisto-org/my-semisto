# 2026-10-29 (Michael) — L'ÉCHÉANCIER ADMINISTRATIF d'une structure, par
# exercice : AG ordinaire, dépôt des comptes, déclarations TVA, listing clients,
# publications au Moniteur… Le catalogue des obligations vit dans le code
# (`AdministrativeCalendar`) et beaucoup se déduisent des données (une
# déclaration TVA inscrite, un exercice approuvé par l'AG). Cette table ne garde
# que ce que les données ne savent pas : « fait le … » posé à la main, « sans
# objet » pour cet exercice (`year`) ou pour toujours (`year` = 0), et les
# échéances propres à une structure (`key` = « custom », avec titre et date).
class CreateAdministrativeDeadlines < ActiveRecord::Migration[8.1]
  def change
    create_table :administrative_deadlines do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.string :key, null: false
      t.integer :year, null: false, default: 0
      t.string :period, null: false, default: ""
      t.string :status, null: false, default: "done"
      t.date :done_on
      t.references :done_by, foreign_key: { to_table: :users }
      t.string :title, null: false, default: ""
      t.date :due_on
      t.text :notes, null: false, default: ""
      t.timestamps
    end
    add_check_constraint :administrative_deadlines, "status IN ('todo', 'done', 'not_applicable')",
                         name: "administrative_deadlines_status_check"
    add_index :administrative_deadlines, %i[structure_id key year period], unique: true,
              where: "key <> 'custom'", name: "index_administrative_deadlines_unique_state"
    add_index :administrative_deadlines, %i[structure_id year]
  end
end
