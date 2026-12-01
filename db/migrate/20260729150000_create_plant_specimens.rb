# Les plantes RÉELLEMENT plantées, rattachées à leur fiche botanique.
#
# 1696 spécimens dorment dans l'ancienne app : espèce, variété, date, lieu, zone,
# quantité, pépinière d'origine, état sanitaire. Aucune base végétale européenne
# ne peut écrire « chez nous, en Wallonie, planté en 2021, sept sur neuf ont
# repris » — c'est ce qui distingue Terranova d'une compilation de PFAF.
#
# Le contenu est inégal (état sanitaire renseigné sur 3 % des lignes, statut sur
# 46 %) : chaque champ s'affiche donc conditionnellement, et rien n'est présenté
# comme une statistique de survie qui n'existe pas.
#
# `legacy_id` porte l'unicité : l'import se rejoue sans jamais dupliquer.
class CreatePlantSpecimens < ActiveRecord::Migration[8.1]
  def change
    create_table :plant_specimens do |t|
      t.references :species, null: false, foreign_key: { to_table: :plant_species }
      t.references :variety, null: true, foreign_key: { to_table: :plant_varieties }
      t.string :name, default: "", null: false
      t.date :planted_on
      t.string :health_status, default: "", null: false
      t.string :status, default: "", null: false
      t.integer :quantity
      t.string :location_name, default: "", null: false
      t.string :zone_name, default: "", null: false
      t.string :nursery_source, default: "", null: false
      t.integer :altitude
      t.text :notes, default: "", null: false
      t.string :legacy_id
      t.timestamps
    end

    add_index :plant_specimens, :legacy_id, unique: true
    add_index :plant_specimens, :planted_on
  end
end
