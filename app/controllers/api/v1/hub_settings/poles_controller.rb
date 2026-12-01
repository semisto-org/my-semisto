module Api
  module V1
    module HubSettings
      # Les PÔLES du hub, en écriture (admins) : ajouter en bas de la liste
      # (`Hub#add_pole!`), renommer, activer/désactiver. La lecture reste
      # `GET /poles`, ouverte à tout membre.
      class PolesController < BaseController
        def create
          label = attrs(:pole, :label)[:label]
          return render_error("param_missing", :bad_request, param: "label") if label.blank?

          pole = current_hub.add_pole!(label)
          render json: { pole: pole_json(pole) }, status: :created
        end

        def update
          pole = current_hub.poles.find(params[:id])
          pole.update!(attrs(:pole, :label, :enabled))
          render json: { pole: pole_json(pole) }
        end

        private

        def pole_json(pole)
          { id: pole.id, canonical_key: pole.canonical_key, label: pole.label,
            enabled: pole.enabled, position: pole.position }
        end
      end
    end
  end
end
