# T7 Réunions (ISC-825/D16, #997) — L'EMPREINTE VOCALE d'une personne, SCELLÉE
# AU HUB. C'est de la biométrie : la clé unique est (user, hub) et pas `user`
# seul, précisément pour qu'une empreinte enrôlée chez Semisto ne serve JAMAIS
# à reconnaître quelqu'un dans un autre hub — même compte, même voix, deux
# empreintes étanches. La décision est de Michael (D16), elle est ici en dur
# dans le schéma plutôt que dans un scope qu'on oublie d'écrire.
#
# `embedding` : le vecteur 512-d, MOYENNE normalisée des attributions confirmées
# (chaque correction humaine l'enrichit — D16). `samples_count` : combien de
# voix confirmées l'ont nourrie, ce qui pondère la mise à jour. `dimensions` :
# la taille du vecteur, pour refuser proprement un mélange d'encodeurs le jour
# où le modèle change (une empreinte eres2net 512-d ne se compare pas à autre
# chose).
class CreateVoicePrints < ActiveRecord::Migration[8.1]
  def change
    create_table :voice_prints do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :hub, null: false, foreign_key: true
      t.jsonb :embedding, null: false
      t.integer :dimensions, null: false
      t.integer :samples_count, null: false, default: 0
      t.datetime :last_enrolled_at
      t.timestamps
    end
    add_index :voice_prints, [ :user_id, :hub_id ], unique: true
  end
end
