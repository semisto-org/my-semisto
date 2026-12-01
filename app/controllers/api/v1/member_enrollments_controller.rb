module Api
  module V1
    # ISC-207 — un admin gère les adhésions de SON hub. Isolation stricte : les
    # enrollments d'un autre hub sont invisibles (scopés sur Current.hub).
    class MemberEnrollmentsController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :require_api_admin!

      def index
        render json: MemberEnrollmentResource.new(hub_scope.order(:id)).serialize
      end

      def create
        enrollment = hub_scope.create!(
          member_id: params.require(:member_enrollment).require(:member_id),
          status: params.dig(:member_enrollment, :status) || "active"
        )
        render json: MemberEnrollmentResource.new(enrollment).serialize, status: :created
      end

      def destroy
        hub_scope.find(params[:id]).destroy!
        head :no_content
      end

      private

      def hub_scope = MemberEnrollment.where(hub: Current.hub)
    end
  end
end
