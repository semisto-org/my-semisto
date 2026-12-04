# 2026-12 (Michael) — la carte de l'annuaire montre la COMMUNE, jamais le
# membre. La position d'une commune vient de son seul nom, géocodé une fois
# (Nominatim, à l'enregistrement du profil ou dans la passe de nuit) et gardé
# ici : une page vue n'appelle jamais rien au dehors, et aucune coordonnée de
# membre n'entre dans le calcul. `key` est le nom normalisé (sans accents, en
# minuscules) ; une ligne sans coordonnées est une commune que Nominatim n'a
# pas trouvée, réessayée chaque nuit.
class CreateCommunePositions < ActiveRecord::Migration[8.1]
  def change
    create_table :commune_positions do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.decimal :latitude, precision: 10, scale: 6
      t.decimal :longitude, precision: 10, scale: 6
      t.datetime :geocoded_at
      t.timestamps
    end
    add_index :commune_positions, :key, unique: true
  end
end
