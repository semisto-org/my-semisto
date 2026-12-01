# L'outil « Rétrospective » (Michael, 2026-10-27) — la trame « Rétro de fin de
# projet — Design Labs » devenue un outil de projet. Trois recordables de la
# spine : la racine de l'outil, une rétro (une séance), un post-it.
class CreateRetrospectives < ActiveRecord::Migration[8.1]
  def change
    create_table :retrospective_boards do |t|
      t.timestamps
    end

    create_table :retrospectives do |t|
      t.string :kind, null: false, default: "end_of_project"
      t.date :held_on
      t.references :facilitator, foreign_key: { to_table: :users }
      t.jsonb :project_sheet, null: false, default: {}
      t.string :client_rating
      t.text :client_liked
      t.text :client_wished
      t.text :key_moments
      t.text :tensions
      t.jsonb :aar, null: false, default: {}
      t.jsonb :checklist, null: false, default: {}
      t.jsonb :follow_up_observations, null: false, default: {}
      t.date :follow_up_on
      # La liste de tâches où vivent les actions décidées (un Todolist du projet).
      t.bigint :actions_list_id
      t.timestamps
    end

    create_table :retro_notes do |t|
      t.string :kind, null: false
      t.bigint :voter_ids, array: true, null: false, default: []
      t.timestamps
    end
  end
end
