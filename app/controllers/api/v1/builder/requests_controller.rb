module Api
  module V1
    module Builder
      # ISC-1154 (#1183) — LA LENTILLE PAR L'API, AUX MÊMES PARAMÈTRES.
      #
      # `sort, kind, status, tag, screen, mine, following, unanswered, page` —
      # exactement ceux de l'écran, parce que c'est le MÊME objet qui les lit
      # (`BuilderRequestQuery`). Deux implémentations auraient fini par répondre
      # deux choses différentes à `?status=declined`, et personne n'aurait su
      # laquelle croire.
      #
      # Scope `projecto` : lire les demandes est ouvert à tout membre, comme
      # l'écran (`Builder::BaseController` ne réclame aucun grant en lecture).
      class RequestsController < BaseController
        before_action { require_scope!(:projecto) }

        PAGE = 50

        def index
          query = BuilderRequestQuery.new(scope: demandes, params: params,
                                          user: Current.user, builder: builder_scope?)
          page = [ params[:page].to_i, 1 ].max
          # `serializable_hash` et non `serialize` : le second rend une CHAÎNE
          # JSON déjà enveloppée dans sa racine, qu'il faudrait reparser pour y
          # ajouter le total et la page. Le premier rend le tableau de hachages,
          # qu'on compose ici avec ce que la lentille sait en plus.
          render json: {
            requests: RecordingResource.new(paginer(query.recordings, page)).serializable_hash,
            total: query.count, page: page, sort: query.sort, filters: query.filters
          }
        end

        private

        # La pagination est un OFFSET sur la relation déjà triée : la lentille
        # borne à 200, l'API rend des pages de 50 — un agent qui parcourt tout
        # ne doit pas buter sur un plafond d'écran.
        def paginer(relation, page) = relation.offset((page - 1) * PAGE).limit(PAGE)
      end
    end
  end
end
