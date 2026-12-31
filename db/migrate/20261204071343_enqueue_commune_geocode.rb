# 2026-12 — au déploiement, la table `commune_positions` est vide : sans cette
# passe, la carte de l'annuaire resterait sans épingle jusqu'à la passe de nuit.
# On ENFILE la passe des communes (perform_later) : aucun appel réseau pendant
# la migration ; le job géocode ensuite au rythme de Nominatim. En production
# seulement : ni le développement, ni `bin/schema-dump`, ni les tests n'enfilent
# d'appels à Nominatim.
class EnqueueCommuneGeocode < ActiveRecord::Migration[8.1]
  def up
    MunicipalityGeocodeJob.perform_later if Rails.env.production?
  end

  def down
    # Rien à défaire : la passe ne fait que remplir un cache.
  end
end
