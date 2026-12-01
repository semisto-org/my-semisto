# 2026-10-22 (Michael) — « Quand l'utilisateur filtre les dépenses ou recettes
# et qu'il revient sur la liste, je veux que ses filtres aient été conservés. »
#
# Chaque visite de la liste RETIENT ses filtres (onglet de statut, recherche,
# trimestre, pôle, montant, justificatif, page) dans la session, par hub et par
# liste. Une adresse NUE (`/administratif/depenses`, celle de la barre, des
# redirections après création ou modification, du lien « Retour ») les REMET :
# on y est renvoyé avec les filtres retenus, si bien que l'adresse dit toujours
# ce qui est filtré et que tous les liens de la liste continuent de les porter.
#
# Pour qu'une liste volontairement SANS filtre ne soit pas confondue avec un
# retour, les liens de la liste qui n'en portent aucun ajoutent
# `filtres=aucun` (`liste_keep`) : c'est le cas d'« Effacer les filtres », de
# l'onglet « Tous » sans autre filtre, de la croix d'une pastille, etc.
#
# La structure n'est pas retenue ici : la barre la porte déjà d'écran en écran.
# L'exercice non plus (`Administratio::Exercice`) ; quand on le change sur la
# liste, le trimestre retenu — d'une autre année — est oublié.
module Administratio::FiltresMemorises
  extend ActiveSupport::Concern

  CLES = (AdministratioListeHelper::LISTE_PARAMS - %w[structure_id] + %w[page]).freeze
  MARQUEUR = AdministratioListeHelper::MARQUEUR_SANS_FILTRE
  SESSION = :administratio_filtres

  class_methods do
    def memorise_filtres(liste, only: :index)
      before_action(only: only) { filtres_memorises(liste.to_s) }
    end
  end

  private

  def filtres_memorises(liste)
    return unless request.get? && request.format.html?
    requete = request.query_parameters
    if requete.keys.intersect?(CLES) || requete.key?(MARQUEUR.keys.first.to_s)
      retenir_filtres(liste, requete.slice(*CLES).compact_blank)
    elsif (retenus = filtres_retenus(liste)).present?
      retenus = retenus.except("quarter", "page") if requete["exercice"].present?
      redirect_to url_for(requete.merge(retenus).merge(only_path: true)) if retenus.present?
    end
  end

  def filtres_retenus(liste)
    memoire = session[SESSION]
    return {} unless memoire.is_a?(Hash)
    retenus = memoire.dig(current_hub.id.to_s, liste)
    retenus.is_a?(Hash) ? retenus.slice(*CLES) : {}
  end

  def retenir_filtres(liste, filtres)
    memoire = session[SESSION].is_a?(Hash) ? session[SESSION].deep_dup : {}
    par_hub = memoire[current_hub.id.to_s].is_a?(Hash) ? memoire[current_hub.id.to_s] : {}
    if filtres.empty? then par_hub.delete(liste) else par_hub[liste] = filtres.to_h end
    memoire[current_hub.id.to_s] = par_hub
    session[SESSION] = memoire
  end
end
