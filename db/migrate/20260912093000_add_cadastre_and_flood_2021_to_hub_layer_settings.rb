# #1192 (ISC-1209) — LES DEUX NOUVEAUX CALQUES ARRIVENT SANS GESTE DE PERSONNE.
#
# Le catalogue s'enrichit de `cadastre` et `flood_2021` ; le RÉGLAGE d'un hub,
# lui, est une liste explicite de clés (`WalOnMapLayers.stored`) — un hub qui a
# déjà paramétré ses neuf calques ne verrait donc jamais les deux nouveaux tant
# qu'un admin n'aurait pas rouvert `/conceptio/settings`. Michael a demandé les
# calques, pas une visite dans un écran de réglages.
#
# La passe appelle le MODÈLE (`WalOnMapLayers.backfill_stored!`) au lieu de
# recopier le `UPDATE` ici : recopié, il divergerait au premier changement, et
# c'est la copie — celle que personne ne relit — qui tournerait en production.
# C'est aussi ce qui rend ISC-1209 testable ailleurs qu'en rejouant une
# migration. La méthode est idempotente et respecte une opacité déjà posée.
class AddCadastreAndFlood2021ToHubLayerSettings < ActiveRecord::Migration[8.1]
  CLE = "conceptio_wal_on_map_layers".freeze

  def up
    WalOnMapLayers.backfill_stored!(%w[cadastre flood_2021])
  end

  def down
    execute(<<~SQL.squish)
      UPDATE hubs
         SET settings = jsonb_set(
               settings, '{#{CLE}}',
               (settings -> '#{CLE}') - 'cadastre' - 'flood_2021')
       WHERE settings ? '#{CLE}'
         AND jsonb_typeof(settings -> '#{CLE}') = 'object'
    SQL
  end
end
