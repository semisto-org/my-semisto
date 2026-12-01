# ISC-238/241 — sérialisation réseau d'un hub : identité + config + agrégats.
# JAMAIS de contenu (aucun titre de recording, aucun nom de contact/membre).
class HubResource
  include Alba::Resource

  root_key :hub, :hubs

  attributes :id, :name, :slug, :default_locale, :country, :currency, :created_at

  # Agrégats seulement (HubStats#to_h ne renvoie que des compteurs/volumes).
  attribute :stats do |hub|
    hub.stats.to_h
  end
end
