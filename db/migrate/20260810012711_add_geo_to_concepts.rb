# 7b.4-V1 T8b (ISC-500) — l'ancrage géographique de la scène (centre Lambert 72)
# et le CACHE des données WalOnMap par projet : la grille d'altitudes (MNT
# LiDAR) et ses métadonnées. Les courbes se recalculent de la grille cachée —
# zéro appel au réaffichage ou au changement d'équidistance.
class AddGeoToConcepts < ActiveRecord::Migration[8.1]
  def change
    add_column :concepts, :geo, :jsonb, default: {}, null: false
  end
end
