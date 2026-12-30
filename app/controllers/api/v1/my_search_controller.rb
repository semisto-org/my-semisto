module Api
  module V1
    # v2 : la recherche de l'app web, tous mes hubs fusionnés
    # (`RecherchePersonnelle`). Même index et même portée que l'écran v1, hub
    # par hub ; `q` vide rend une liste vide (l'écran affiche alors un conseil).
    #
    # Les filtres de la page v1 : `outil`, `tri`, `periode`, `personne`,
    # `sans_chats`, `archives`, `projets` (ou `portee=current&projet=`), plus
    # `hub_id` pour la ramener à un seul de mes hubs. Les sections projets,
    # conversations et contacts suivent la même règle d'accès que la v1.
    class MySearchController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        recherche = RecherchePersonnelle.new(Current.user, q: params[:q], outil: params[:tool],
                                                           tri: params[:sort], periode: params[:period],
                                                           personne: params[:person], sans_chats: params[:without_chats],
                                                           archives: params[:archived], projets: projets,
                                                           portee: params[:portee], projet: params[:project],
                                                           hub_id: params[:hub_id], contacts: contacts_permis?)
        render json: { my_search: recherche.as_json }
      end

      private

      # Les contacts sont la lentille `contacto` : un jeton Bearer `projecto` seul n'y
      # lit rien. La session de l'écran garde la section, comme la v1.
      def contacts_permis?
        screen_session? || @current_api_token.scope?(:contacto, Current.hub)
      end

      # `projets=1,2` ou `projets[]=1&projets[]=2` : des chaînes seulement, jamais un objet.
      def projets
        brut = params[:projects]
        brut.is_a?(Array) ? brut.select { _1.is_a?(String) } : (brut.is_a?(String) ? [ brut ] : [])
      end
    end
  end
end
