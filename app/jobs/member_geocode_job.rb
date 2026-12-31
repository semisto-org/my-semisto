# 2026-11-04 (Michael) — la passe de rattrapage de la géolocalisation des
# membres : chaque nuit, chaque membre qui a une ville mais pas de position
# (fiches d'avant le calcul automatique, imports, échec réseau du moment) est
# géolocalisé, puis chaque commune pas encore connue de la carte de
# l'annuaire (`CommunePosition`). Une requête par seconde au plus : c'est la
# règle de Nominatim.
class MemberGeocodeJob < ApplicationJob
  queue_as :default

  PAUSE = 1.1

  # Un seul job à la fois parle à Nominatim (avec MunicipalityGeocodeJob).
  limits_concurrency key: ->(*) { "nominatim" }, group: "Nominatim", to: 1, duration: 3.hours

  def perform(pause: PAUSE)
    Member.needing_geocode.find_each do |member|
      member.geocode_city
      member.update_columns(latitude: member.latitude, longitude: member.longitude) if member.latitude.present?
      sleep pause if pause.positive?
    end
    # Puis les communes de la carte de l'annuaire, au même rythme.
    CommunePosition.geocode_pending!(pause: pause)
  end
end
