# ISC-602 — le calque de croquis : les notes de terrain dessinées à main levée
# SUR le plan (crayon, tablette graphique, souris), comme on annote un tirage
# papier ou une vue drone imprimée. Recordable enfant de la scène Concept —
# corbeille, activité, recherche et API héritées par construction.
#
# La donnée est le TRAIT vectoriel, jamais le pixel : `strokes` porte des
# traits {tool, color, size, points[[x,y,pression]]} en coordonnées normalisées
# 0..1 — rejouables, effaçables trait par trait, légers.
class CreateSketchLayers < ActiveRecord::Migration[8.1]
  def change
    create_table :sketch_layers do |t|
      t.string :name, null: false
      t.jsonb :strokes, null: false, default: []
      t.timestamps
    end
  end
end
