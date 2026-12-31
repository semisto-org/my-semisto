# 2026-12 — la passe des communes de la carte de l'annuaire, seule : géocode
# chaque commune que l'on ne connaît pas encore (une requête par clé de
# commune, jamais par membre, une par seconde au plus). Enfilée au déploiement
# (migration EnqueueCommuneGeocode) et quand un profil change de ville vers une
# commune inconnue ; la passe de nuit (MemberGeocodeJob) la rejoue aussi.
class MunicipalityGeocodeJob < ApplicationJob
  queue_as :default

  # Un seul job à la fois parle à Nominatim (avec MemberGeocodeJob).
  limits_concurrency key: ->(*) { "nominatim" }, group: "Nominatim", to: 1, duration: 3.hours

  # Après l'enregistrement d'un profil (écran v1 et API v2) : enfile la passe si
  # la ville a changé vers une commune encore sans point. Le seul point d'entrée
  # des deux formulaires ; aucune requête n'est faite ici.
  def self.after_profile_save(member)
    return unless member.saved_change_to_city? && CommunePosition.unknown_city?(member.city)

    set(wait: 2.seconds).perform_later
  end

  def perform(pause: MemberGeocodeJob::PAUSE)
    CommunePosition.geocode_pending!(pause: pause)
  end
end
