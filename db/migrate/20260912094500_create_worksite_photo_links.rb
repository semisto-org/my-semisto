# ISC-931 (#1051, phase 2) — UNE PHOTO SE RATTACHE À CE QU'ELLE MONTRE.
#
# Deux colonnes, et chacune dit pourquoi elle est là.
#
# `asset_id` est l'identifiant IMMICH, et jamais un identifiant local : Terranova
# ne garde aucune ligne par média (l'album se relit à chaque « Rafraîchir », qui
# fabrique des objets `Media` neufs), donc une clé locale serait perdue au
# premier rafraîchissement. C'est le contrat de persistance déjà posé par la
# phase 1 pour les positions manuelles (`Concept#album["positions"]`) — même
# raison, même clé.
#
# `subject_recording_id` pointe la SPINE et non le recordable : c'est le
# `Recording` qui porte le statut (actif / corbeille), donc c'est lui qu'il faut
# interroger pour savoir si un lien est encore vivant. Pointer `plant_markers.id`
# ou `canvas_features.id` directement aurait demandé un second champ de type et
# une jointure par nature d'élément, pour perdre au passage la seule information
# qui rend « pas de lien mort » vérifiable.
class CreateWorksitePhotoLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :worksite_photo_links do |t|
      t.string :asset_id, null: false
      t.references :subject_recording, null: false, foreign_key: { to_table: :recordings }
      t.timestamps
    end

    # La lecture « depuis le bord du sujet » (les photos de CE plant) et la
    # lecture « depuis le bord de la photo » (ce que montre CET asset) sont les
    # deux seules requêtes du module : une par index.
    add_index :worksite_photo_links, [ :subject_recording_id, :asset_id ],
              name: "index_worksite_photo_links_on_subject_and_asset"
    add_index :worksite_photo_links, :asset_id
  end
end
