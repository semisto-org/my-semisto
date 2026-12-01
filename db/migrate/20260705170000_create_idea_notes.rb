# Phase 6b (parité Academy, inc. 6) — le backlog d'IDÉES d'activités du hub, repris
# de legacy academy_idea_notes (title, content, category, tags). Une idée précède
# une activité : on capture un concept de formation/visite avant de le concrétiser.
# Hub-scopé (patron Tag/Pole/TrainingType) — pas un recordable (référentiel, pas du
# contenu de projet). Scories Notion exclues.
class CreateIdeaNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :idea_notes do |t|
      t.references :hub, null: false, foreign_key: true, index: true
      t.string :title, null: false
      t.text   :content, default: "", null: false
      t.string :category, default: "", null: false
      t.jsonb  :tags, default: [], null: false
      t.timestamps
    end
  end
end
