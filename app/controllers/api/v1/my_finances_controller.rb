module Api
  module V1
    # v2 (F1b) : la lentille Finances en React (`/app/finances`), dans le hub
    # courant. La garde est celle de la v1 (`Financio::BaseController`, grant
    # `financio`) : le scope `financio`, soit le jeton ∩ le grant réel de la
    # personne DANS ce hub, relu à chaque requête. Sans lui : 403
    # `insufficient_scope`. Tout est en lecture. La structure se choisit par
    # `structure_id` (un id du hub, ou "all") ; une structure d'un autre hub ne
    # sélectionne rien d'autre que la structure par défaut du hub.
    class MyFinancesController < Financio::BaseController
      # GET /my/finances/overview?structure_id=
      def overview
        page = ::Financio::OverviewPage.new(hub: current_hub, structure_id: params[:structure_id])
        render json: { finances_overview: page.as_json }
      end
    end
  end
end
