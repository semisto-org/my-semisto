module Api
  module V1
    # v2 : les carnets de l'Espace Membre (`CarnetsMembre`), ce que rendent les
    # écrans My Semisto `MySemisto::CarnetsController#index`, `#show` et `#thank`.
    # Pour MA fiche membre, tous hubs (les carnets des hubs où j'adhère). Sans
    # fiche membre : 404 `no_member` ; pas membre de l'association : 403
    # `not_a_member`, sauf en prise d'identité, comme la v1. Un carnet hors de
    # portée (brouillon, autre hub) : 404. Un jeton doit porter `projecto`.
    #
    # Ouvrir la liseuse compte une lecture, comme la v1 (pas en prise
    # d'identité). Le merci (0,1 Semos vers les auteurs, `CarnetThank`) est
    # réservé à l'écran (403 `screen_only` pour un jeton Bearer), refusé en
    # prise d'identité (403 `impersonation_refused`), et quand il
    # n'est pas possible (déjà fait, aucun auteur joignable) : 422 `refused`.
    class MyNotebooksController < BaseController
      before_action -> { require_scope!(:projecto) }
      # Le merci fait sortir des Semos : un geste de l'écran seulement, jamais d'un jeton.
      before_action :require_screen!, only: :thank
      before_action :load_carnets
      before_action :load_carnet, only: %i[show thank]

      def index
        render json: { notebooks: @carnets.as_json }
      end

      def show
        @carnets.lire!(@carnet)
        render json: { notebook: @carnets.liseuse(@carnet) }
      end

      def thank
        if @carnets.impersonation?
          return render_error("impersonation_refused", :forbidden, message: I18n.t("carnets.impersonation_refused"))
        end
        CarnetThank.thank!(@carnet, @carnets.member)
        render json: { notebook: @carnets.liseuse(@carnet.reload), message: I18n.t("carnets.thanks.flash.sent") }
      rescue CarnetThank::Refused, Semos::Ledger::Error => e
        render_error("refused", :unprocessable_entity, message: e.message)
      end

      private

      def load_carnets
        return if performed?
        @carnets = CarnetsMembre.new(Current.user, impersonation: Current.impersonation.present?)
        return render_error("no_member", :not_found) if @carnets.introuvable?
        render_error("not_a_member", :forbidden) unless @carnets.autorise?
      end

      def load_carnet
        return if performed?
        @carnet = @carnets.carnet(params[:id])
        render_error("not_found", :not_found) unless @carnet
      end
    end
  end
end
