# #1325 (ISC-1372) — LE FOND DE PLAN DEVIENT UNE LISTE.
#
# Une scène ne portait qu'UN fond, soudé à elle (`Concept#background`). Michael,
# 2026-09-19 : « j'ai un autre fond qui est la vue drone de l'automne 2025, puis
# encore un autre qui est la vue drone de 2026, et pouvoir choisir mon fond en
# fonction de ce que je suis en train de faire ».
#
# Ce n'est PAS un recordable (décision de l'issue) : un fond est un réglage de la
# scène, comme la calibration — on ne le commente pas, on ne le cherche pas, on ne
# le met pas à la corbeille. D'où une table simple, enfant du concept.
#
# `pose` : la place du fond DANS la scène, en fractions de scène
# (`{"scale","dx","dy"}`) — deux clichés de drone n'ont jamais le même cadrage, et
# sans pose propre les plants posés sur le premier tomberaient à côté sur le
# second. `rotation` est l'ancien `concepts.background_rotation`, porté au fond.
class CreateConceptBackgrounds < ActiveRecord::Migration[8.1]
  def change
    create_table :concept_backgrounds do |t|
      t.references :concept, null: false, foreign_key: true
      t.string :name, null: false, default: ""
      t.integer :position, null: false, default: 0
      t.decimal :rotation, precision: 5, scale: 1, null: false, default: 0.0
      t.jsonb :pose, null: false, default: {}
      t.jsonb :tiles, null: false, default: {}
      t.jsonb :drone, null: false, default: {}
      t.timestamps
    end

    add_index :concept_backgrounds, [ :concept_id, :position ]

    # Le fond que voit quiconque n'a rien choisi — et celui qu'impriment le PDF,
    # la page publique et tout appelant qui ignore la liste.
    add_reference :concepts, :default_background,
                  foreign_key: { to_table: :concept_backgrounds, on_delete: :nullify }
  end
end
