# La mémoire des filtres des listes Dépenses et Recettes : dans la session du
# navigateur, par hub et par liste. Elle est LUE ET ÉCRITE par la v1
# (`Administratio::FiltresMemorises`) et par l'écran React (API
# `/my/administratif/filtres/:liste`) : tant que les deux vivent, ce que l'un
# retient, l'autre le rend.
module Administratio::MemoireFiltres
  LISTES = %w[depenses recettes].freeze
  CLES = (AdministratioListeHelper::LISTE_PARAMS - %w[structure_id] + %w[page]).freeze
  SESSION = :administratio_filtres

  module_function

  # Les filtres retenus pour ce hub et cette liste ({} si rien).
  def lire(session, hub, liste)
    memoire = session[SESSION]
    return {} unless memoire.is_a?(Hash)
    retenus = memoire.dig(hub.id.to_s, liste.to_s)
    retenus.is_a?(Hash) ? retenus.slice(*CLES) : {}
  end

  # Retient ces filtres (seules les clés connues, sans valeur vide) ; aucun
  # filtre : la liste est oubliée.
  def retenir(session, hub, liste, filtres)
    filtres = filtres.to_h.stringify_keys.slice(*CLES).select { |_, v| v.is_a?(String) && v.present? }
    memoire = session[SESSION].is_a?(Hash) ? session[SESSION].deep_dup : {}
    par_hub = memoire[hub.id.to_s].is_a?(Hash) ? memoire[hub.id.to_s] : {}
    if filtres.empty? then par_hub.delete(liste.to_s) else par_hub[liste.to_s] = filtres end
    memoire[hub.id.to_s] = par_hub
    session[SESSION] = memoire
    filtres
  end
end
