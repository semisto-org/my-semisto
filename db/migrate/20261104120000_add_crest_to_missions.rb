# 2026-11-04 — FOOD FOREST HEROES, étape 7 : l'écusson d'une mission, une
# illustration générée dans My Semisto par l'API Magnific (clé
# `MAGNIFIC_API_KEY`, posée dans Coolify). L'image elle-même est un
# ActiveStorage (`crest`) ; ces colonnes suivent la génération en cours.
class AddCrestToMissions < ActiveRecord::Migration[8.1]
  def change
    change_table :missions, bulk: true do |t|
      t.string :crest_status
      t.string :crest_task_id
      t.integer :crest_attempts, null: false, default: 0
      t.text :crest_error
    end
  end
end
