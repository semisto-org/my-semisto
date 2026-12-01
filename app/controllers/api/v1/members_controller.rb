module Api
  module V1
    # ISC-207 — Member est une identité GLOBALE : lecture pour tout token projecto,
    # création réservée aux admins de hub (gouvernance de l'annuaire global).
    class MembersController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :require_api_admin!, only: :create

      # `?email=` — LA personne qui porte cette adresse, principale ou secondaire
      # confirmée (2026-10-21) : 0 ou 1 membre.
      def index
        scope = if params[:email].present?
          Member.where(id: Member.find_by_any_email(params[:email])&.id)
        else
          Member.order(:email)
        end
        render json: MemberResource.new(scope.includes(:secondary_emails)).serialize
      end

      def show
        render json: MemberResource.new(Member.find(params[:id])).serialize
      end

      def create
        member = Member.create!(create_params)
        render json: MemberResource.new(member).serialize, status: :created
      end

      private

      def create_params
        params.require(:member).permit(:email, :name, :locale)
      end
    end
  end
end
