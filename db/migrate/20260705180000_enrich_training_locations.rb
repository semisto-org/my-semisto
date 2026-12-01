# Phase 6b (parité Academy, inc. 7) — enrichissement des lieux de formation, repris
# de legacy academy_training_locations : capacité, hébergement, géoloc, type de lieu,
# types d'activité compatibles, galerie, site web, pays. Aide à CHOISIR un lieu selon
# la taille du groupe, l'hébergement et le type d'activité. Hub-scopé (référentiel).
class EnrichTrainingLocations < ActiveRecord::Migration[8.1]
  def change
    change_table :training_locations, bulk: true do |t|
      t.integer :capacity                                        # nombre de places (nil = non précisé)
      t.boolean :has_accommodation, default: false, null: false  # hébergement sur place
      t.decimal :latitude, precision: 10, scale: 6
      t.decimal :longitude, precision: 10, scale: 6
      t.string  :location_type, default: "", null: false         # ferme, salle, extérieur…
      t.string  :country, default: "", null: false
      t.string  :website_url, default: "", null: false
      t.jsonb   :compatible_training_type_ids, default: [], null: false # types d'activité adaptés
      t.jsonb   :photo_gallery, default: [], null: false
    end
  end
end
