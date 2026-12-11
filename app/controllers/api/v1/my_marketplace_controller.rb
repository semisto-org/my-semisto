module Api
  module V1
    # v2 : l'écran « Marketplace » des membres, tous mes hubs d'adhésion réunis
    # (`MarketplaceDuMembre`, qui reprend `MySemisto::MarketplaceController#index`).
    # Lecture seule : publier, demander, modérer restent des gestes de la v1.
    # Comme la v1 (`require_asbl_member!`), la marketplace est réservée aux
    # membres de l'ASBL : 403 `not_a_member` sinon. Tous mes hubs d'adhésion
    # sont lus ensemble, X-Hub-Id ne les restreint pas (comme la page v1).
    class MyMarketplaceController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }

      def index
        member = current_member
        return render_error("not_a_member", :forbidden) unless member&.asbl_member?
        marketplace = MarketplaceDuMembre.new(member, kind: params[:kind], filter: params[:filter], q: params[:q],
                                         pay: params[:pay], validated: params[:validated])
        render json: { my_marketplace: marketplace.as_json }
      end
    end
  end
end
