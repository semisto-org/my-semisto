# « Pouce levé » sur une espèce ou une variété : le signal le plus léger qu'un
# concepteur puisse laisser à ses pairs — « celle-ci, je la recommande ».
#
# Distinct d'un commentaire (qui demande d'écrire) et d'une palette (qui engage un
# projet) : c'est un vote d'estime, et sa valeur tient à ce qu'on VOIE qui l'a
# donné — d'où l'affichage en pile d'avatars plutôt qu'un simple compteur.
class CreatePlantThumbs < ActiveRecord::Migration[8.1]
  def change
    create_table :plant_thumbs do |t|
      t.references :target, polymorphic: true, null: false
      t.references :member, null: false, foreign_key: true
      t.timestamps
      t.index %i[target_type target_id member_id], unique: true, name: "index_plant_thumbs_uniqueness"
    end
  end
end
