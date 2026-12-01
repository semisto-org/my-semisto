# Le fond de plan d'un projet est souvent un cliché de drone, pris au cap du
# vol — pas nord en haut. Or la scène EST nord-haut : `geo_bbox` pose l'emprise
# Lambert sans rotation, et les calques WalOnMap arrivent orientés. C'est donc
# l'image qui doit tourner pour rejoindre la scène.
class AddBackgroundRotationToConcepts < ActiveRecord::Migration[8.1]
  def change
    add_column :concepts, :background_rotation, :decimal, precision: 5, scale: 1,
                                                          default: 0.0, null: false
  end
end
