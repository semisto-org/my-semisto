module Api
  module V1
    # v2 : les SUJETS DEMANDÉS des carnets, comme l'écran My Semisto
    # `MySemisto::NotebookRequestsController` (`NotebookRequests`) : les demandes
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

      include NotebooksApi

      before_action :refuse_impersonation, except: :index
      before_action :load_requests
      before_action :load_request, only: %i[destroy vote unvote]

      def index
        render json: { requests: @requests.as_json }
      end

      def create
        hub = chosen_hub
        request = NotebookRequest.new(hub: hub, member: @notebooks.member, **params.permit(:title, :description).to_h.symbolize_keys)
        request.errors.add(:hub, :blank) unless hub
        return render_invalid(request) if request.errors.any? || !request.save

        render json: { requests: @requests.as_json, request_id: request.id, message: I18n.t("carnets.requests.flash.created") }, status: :created
      end

      def vote
        @pending_request.vote!(@notebooks.member)
        render json: { requests: @requests.as_json }
      end

      def unvote
        @pending_request.unvote!(@notebooks.member)
        render json: { requests: @requests.as_json }
      end

      def destroy
        unless @requests.retirable?(@pending_request)
          return render_error("cannot_withdraw", :conflict, message: I18n.t("carnets.requests.flash.cannot_withdraw"))
        end

        @pending_request.destroy!
        render json: { requests: @requests.as_json, message: I18n.t("carnets.requests.flash.withdrawn") }
      end

      private

      def load_requests
        return if performed?
        @requests = NotebookRequests.new(@notebooks)
      end

      def load_request
        return if performed?
        @pending_request = @requests.request(params[:id])
        render_error("not_found", :not_found) unless @pending_request
      end
    end
  end
end
