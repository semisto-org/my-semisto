# Refonte, étape 8 (Michael, 2026-10-18 : « Je choisis my.semisto.org ») — UNE
# SEULE ADRESSE. Terranova et My Semisto deviennent un seul site, servi sur
# l'adresse canonique (`CANONICAL_HOST`) ; les autres adresses y renvoient.
#
# La bascule est un seul geste de configuration, réversible : poser
# `CANONICAL_HOST=my.semisto.org`. Tant que `MY_SEMISTO_HOST` vaut une AUTRE
# adresse, le portail y reste un site à part, à la racine (le régime d'avant) ;
# dès qu'il vaut l'adresse canonique, il n'est plus « dédié » : cette adresse
# sert toute l'app, et le portail vit sous « /my », comme partout ailleurs.
module Address
  module_function

  def canonical_form = ENV["CANONICAL_HOST"].presence || "app.semisto.org"

  # Les adresses où Terranova a vécu et vit : un lien vers l'une d'elles, écrit
  # dans un message avant ou après la bascule, est un lien interne.
  HOSTS = %w[app.semisto.org my.semisto.org].freeze

  def hosts = ([ canonical_form ] + HOSTS).uniq

  # Le host du portail s'il est encore un site à part, sinon nil.
  def dedicated_portal
    host = ENV["MY_SEMISTO_HOST"].presence
    host unless host.nil? || host == canonical_form
  end

  def dedicated_portal?(host) = dedicated_portal.present? && host == dedicated_portal

  # Les sous-chemins du portail que l'ancien site dédié servait à la RACINE
  # (my.semisto.org/academy, /auth/verify…). Une fois l'adresse unique en place,
  # ces liens — mails envoyés, favoris, téléphones — mènent sous « /my ».
  # Aucun ne recouvre une route de l'app (« /activity », si : il reste à l'app).
  FORMER_PORTAL_PATHS = %w[
    academy assemblies auth database designs directory experience login logout
    membership nouvelles nursery profile semos
  ].freeze
end
