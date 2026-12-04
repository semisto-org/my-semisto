# 2026-11-04 (Michael) — la passe de rattrapage de la géolocalisation des
# membres : chaque nuit, chaque membre qui a une ville mais pas de position
# (fiches d'avant le calcul automatique, imports, échec réseau du moment) est
# géolocalisé, puis chaque commune pas encore connue de la carte de
# l'annuaire (`CommunePosition`). Une requête par seconde au plus : c'est la
# règle de Nominatim.
class MemberGeocodeJob < ApplicationJob
  queue_as :default

  PAUSE = 1.1

  def perform(pause: PAUSE)
    Member.needing_geocode.find_each do |member|
      member.geocode_city
      member.update_columns(latitude: member.latitude, longitude: member.longitude) if member.latitude.present?
      sleep pause if pause.positive?
    end
    geocode_communes(pause)
  end

  private

  # 2026-12 — les communes de la carte de l'annuaire, géocodées sur leur seul
  # nom : celles qu'on ne connaît pas encore, et celles que Nominatim n'avait
  # pas trouvées. Une page vue ne géocode jamais ; c'est ici que ça se rattrape.
  def geocode_communes(pause)
    connues = CommunePosition.located.pluck(:key).to_set
    Member.where.not(city: [ nil, "" ]).distinct.pluck(:city).each do |city|
      key = CommunePosition.key_for_city(city)
      next if key.nil? || connues.include?(key)

      CommunePosition.ensure_for_city!(city)
      connues << key
      sleep pause if pause.positive?
    end
  end
end
