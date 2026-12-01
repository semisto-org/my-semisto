# Un specimen de palette peut être rattaché à une ESPÈCE, pas seulement à une
# variété.
#
# Le tiroir « Ajouter depuis la pépinière » propose espèces ET variétés côte à
# côte. Une variété ajoutée arrivait rattachée ; une espèce arrivait avec son
# seul nom latin en texte libre — `variety_id` nil, donc `catalogued?` faux,
# donc TOUTES les colonnes botaniques à « — » (rusticité, exposition, besoin en
# eau, système racinaire, fonctions), alors que ces données vivent précisément
# sur `plant_species` et qu'on venait de les choisir dans le catalogue. Le
# designer n'avait aucun moyen de savoir que choisir l'espèce plutôt qu'un de
# ses cultivars lui coûtait la fiche entière.
#
# Nullable : un specimen saisi à la main, hors catalogue, reste légitime (c'est
# le sens de « — »). La colonne s'ajoute, rien ne se copie — « une donnée, une
# maison » : le botanique reste lu de Planto.
class AddSpeciesToPaletteItems < ActiveRecord::Migration[8.1]
  def change
    add_reference :palette_items, :species, null: true, index: true,
                  foreign_key: { to_table: :plant_species }
  end
end
