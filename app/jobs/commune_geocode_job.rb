# 2026-12 — la passe des communes de la carte de l'annuaire, seule : géocode
# chaque commune que l'on ne connaît pas encore (une requête par clé de
# commune, jamais par membre, une par seconde au plus). Enfilée au déploiement
# (migration EnqueueCommuneGeocode) et quand un profil change de ville vers une
# commune inconnue ; la passe de nuit (MemberGeocodeJob) la rejoue aussi.
class CommuneGeocodeJob < ApplicationJob
  queue_as :default

  # Un seul job à la fois parle à Nominatim (avec MemberGeocodeJob).
  limits_concurrency key: ->(*) { "nominatim" }, group: "Nominatim", to: 1, duration: 3.hours

  def perform(pause: MemberGeocodeJob::PAUSE)
    CommunePosition.geocode_pending!(pause: pause)
  end
end
