module Api
  module V1
    module Plant
      # ISC-803 — « Demander à Nova de documenter cette fiche », par l'API.
      # `Plant::Documentation.enqueue!` — la même file que le bouton de la
      # fiche : une seule documentation en vol par espèce, si bien que
      # redemander pendant qu'elle cherche ne double rien (`queued: false`).
      # Scope `planto` : demander engage du travail de Nova sur le catalogue.
      class DocumentationsController < BaseController
        before_action -> { require_scope!(:planto) }

        def create
          species = ::Plant::Species.find(params.require(:species_id))
          documentation = ::Plant::Documentation.enqueue!(species, requested_by: Current.user)
          render json: { species_id: species.id, queued: documentation.present?,
                         documentation_id: documentation&.id },
                 status: documentation ? :created : :ok
        end
      end
    end
  end
end
