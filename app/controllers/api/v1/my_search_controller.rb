module Api
  module V1
    # v2 : la recherche de l'app web, tous mes hubs fusionnés
    # (`PersonalSearch`). Même index et même portée que l'écran v1, hub
    # par hub ; `q` vide rend une liste vide (l'écran affiche alors un conseil).
    #
    # Les filtres de la page v1 : `tool`, `sort_order`, `period`, `person`,
    # `without_chats`, `archives`, `projects` (ou `scope=current&projet=`), plus
    # `hub_id` pour la ramener à un seul de mes hubs. Les sections projets,
    # conversations et contacts suivent la même règle d'accès que la v1.
    class MySearchController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        search = PersonalSearch.new(Current.user, q: params[:q], tool: params[:tool],
                                                           sort_order: params[:sort], period: params[:period],
                                                           person: params[:person], without_chats: params[:without_chats],
                                                           archives: params[:archived], projects: projects,
                                                           scope: params[:scope], project: params[:project],
                                                           hub_id: params[:hub_id], contacts: allowed_contacts?)
        render json: { my_search: search.as_json }
      end

      private

      # Les contacts sont la lentille `contacto` : un jeton Bearer `projecto` seul n'y
      # lit rien. La session de l'écran garde la section, comme la v1.
      def allowed_contacts?
        screen_session? || @current_api_token.scope?(:contacto, Current.hub)
      end

      # `projects=1,2` ou `projects[]=1&projets[]=2` : des chaînes seulement, jamais un objet.
      def projects
        raw = params[:projects]
        raw.is_a?(Array) ? raw.select { _1.is_a?(String) } : (raw.is_a?(String) ? [ raw ] : [])
      end
    end
  end
end
