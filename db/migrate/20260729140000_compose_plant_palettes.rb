# Une palette cesse d'être une liste de noms pour devenir un projet de plantation.
#
# - `quantity` : on ne plante pas « un aulne », on plante trois aulnes. Sans le
#   nombre, ni l'emprise au sol ni la commande à la pépinière n'ont de sens.
# - `variety_id` : on ne plante pas « Malus domestica », on plante « Belle de
#   Boskoop ». 766 cultivars dorment en base avec leur maturité, leur
#   productivité et leur résistance aux maladies — la matière de la décision.
#
# L'unicité devient double : une espèce seule ne s'ajoute qu'une fois, et chaque
# cultivar une fois — mais l'espèce nue et ses cultivars cohabitent (on veut
# « un pommier, plus Boskoop, plus Reinette » dans la même palette). Deux index
# partiels plutôt qu'un index `NULLS NOT DISTINCT` : la sémantique est explicite
# et ne dépend pas de la version de PostgreSQL.
class ComposePlantPalettes < ActiveRecord::Migration[8.1]
  def change
    add_column :plant_palette_entries, :quantity, :integer, default: 1, null: false
    add_reference :plant_palette_entries, :variety, null: true, index: true

    add_foreign_key :plant_palette_entries, :plant_varieties, column: :variety_id

    remove_index :plant_palette_entries, column: [ :palette_id, :species_id ],
                 name: "index_plant_palette_entries_on_palette_id_and_species_id", unique: true

    add_index :plant_palette_entries, [ :palette_id, :species_id ], unique: true,
              where: "variety_id IS NULL", name: "index_palette_entries_on_bare_species"
    add_index :plant_palette_entries, [ :palette_id, :variety_id ], unique: true,
              where: "variety_id IS NOT NULL", name: "index_palette_entries_on_variety"
  end
end
