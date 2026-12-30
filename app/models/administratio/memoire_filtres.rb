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
  def lire(session, hub, liste)
    memoire = session[SESSION]
    return {} unless memoire.is_a?(Hash)
    retenus = memoire.dig(hub.id.to_s, liste.to_s)
    retenus.is_a?(Hash) ? LegacyPathRedirect.current_params(retenus).slice(*CLES) : {}
  end

  # Retient ces filtres (seules les clés connues, sans valeur vide, chaque valeur
  # plafonnée à LONGUEUR_MAX caractères) ; aucun
  # filtre : la liste est oubliée.
  def retenir(session, hub, liste, filtres)
    filtres = LegacyPathRedirect.current_params(filtres.to_h.stringify_keys).slice(*CLES).select { |_, v| v.is_a?(String) && v.present? }
                     .transform_values { |v| v.first(LONGUEUR_MAX) }
    memoire = session[SESSION].is_a?(Hash) ? session[SESSION].deep_dup : {}
    par_hub = memoire[hub.id.to_s].is_a?(Hash) ? memoire[hub.id.to_s] : {}
    if filtres.empty? then par_hub.delete(liste.to_s) else par_hub[liste.to_s] = filtres end
    memoire[hub.id.to_s] = par_hub
    session[SESSION] = memoire
    filtres
  end
end
