# 2026-11-04 (Michael) — la passe de rattrapage de la géolocalisation des
# membres : chaque nuit, chaque membre qui a une ville mais pas de position
# (fiches d'avant le calcul automatique, imports, échec réseau du moment) est
# géolocalisé. Une requête par seconde au plus : c'est la règle de Nominatim.
class MemberGeocodeJob < ApplicationJob
  queue_as :default

  PAUSE = 1.1

  def perform(pause: PAUSE)
    Member.needing_geocode.find_each do |member|
      member.geocode_city
      member.update_columns(latitude: member.latitude, longitude: member.longitude) if member.latitude.present?
      sleep pause if pause.positive?
    end
  end
end
