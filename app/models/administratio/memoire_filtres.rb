# La mémoire des filtres des listes Dépenses et Recettes : dans la session du
# navigateur, par hub et par liste (la clé de session de l'ancienne liste v1, pour
# que les filtres déjà retenus survivent à la bascule). Lue et écrite par l'écran
# React (API `/my/administration/filters/:liste`).
module Administratio::MemoireFiltres
  LISTES = %w[expenses revenues].freeze
  CLES = %w[q quarter pole_id project_id receipt amount_min amount_max status].freeze
  SESSION = :administratio_filtres
  # La session tient dans un cookie (4 Ko) : une valeur (une recherche collée,
  # par exemple) est plafonnée, sans quoi la session déborde (CookieOverflow).
  LONGUEUR_MAX = 200

  module_function

  # Les filtres retenus pour ce hub et cette liste ({} si rien).
  def lire(session, hub, list)
    memory = session[SESSION]
    return {} unless memory.is_a?(Hash)
    retained = memory.dig(hub.id.to_s, list.to_s)
    retained.is_a?(Hash) ? LegacyPathRedirect.current_params(retained).slice(*CLES) : {}
  end

  # Retient ces filtres (seules les clés connues, sans valeur vide, chaque valeur
  # plafonnée à LONGUEUR_MAX caractères) ; aucun
  # filtre : la liste est oubliée.
  def retenir(session, hub, list, filters)
    filters = LegacyPathRedirect.current_params(filters.to_h.stringify_keys).slice(*CLES).select { |_, v| v.is_a?(String) && v.present? }
                     .transform_values { |v| v.first(LONGUEUR_MAX) }
    memory = session[SESSION].is_a?(Hash) ? session[SESSION].deep_dup : {}
    by_hub = memory[hub.id.to_s].is_a?(Hash) ? memory[hub.id.to_s] : {}
    if filters.empty? then by_hub.delete(list.to_s) else by_hub[list.to_s] = filters end
    memory[hub.id.to_s] = by_hub
    session[SESSION] = memory
    filters
  end
end
