module Api
  module V1
    # v2 : les SUJETS DEMANDÉS des carnets, comme l'écran My Semisto
    # `MySemisto::CarnetRequestsController` (`DemandesDeCarnets`) : les demandes
    # ouvertes des hubs où j'adhère, mon vote, et les dernières réalisées.
    #
    #   GET    /my/notebooks/requests
    #   POST   /my/notebooks/requests           {hub_id, title, description}
    #   DELETE /my/notebooks/requests/:id       (ma demande, sans autre vote que le mien)
    #   POST   /my/notebooks/requests/:id/vote
    #   DELETE /my/notebooks/requests/:id/vote
    #
    # Chaque geste rend la liste à jour ; tous sont refusés en prise d'identité.
    # Une demande hors de mes hubs : 404.
    class MyNotebookRequestsController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include CarnetsApi

      before_action :refuse_impersonation, except: :index
      before_action :load_demandes
      before_action :load_demande, only: %i[destroy vote unvote]

      def index
        render json: { requests: @demandes.as_json }
      end

      def create
        hub = chosen_hub
        demande = CarnetRequest.new(hub: hub, member: @carnets.member, **params.permit(:title, :description).to_h.symbolize_keys)
        demande.errors.add(:hub, :blank) unless hub
        return render_invalid(demande) if demande.errors.any? || !demande.save

        render json: { requests: @demandes.as_json, request_id: demande.id, message: I18n.t("carnets.requests.flash.created") }, status: :created
      end

      def vote
        @demande.vote!(@carnets.member)
        render json: { requests: @demandes.as_json }
      end

      def unvote
        @demande.unvote!(@carnets.member)
        render json: { requests: @demandes.as_json }
      end

      def destroy
        unless @demandes.retirable?(@demande)
          return render_error("cannot_withdraw", :conflict, message: I18n.t("carnets.requests.flash.cannot_withdraw"))
        end

        @demande.destroy!
        render json: { requests: @demandes.as_json, message: I18n.t("carnets.requests.flash.withdrawn") }
      end

      private

      def load_demandes
        return if performed?
        @demandes = DemandesDeCarnets.new(@carnets)
      end

      def load_demande
        return if performed?
        @demande = @demandes.demande(params[:id])
        render_error("not_found", :not_found) unless @demande
      end
    end
  end
end
