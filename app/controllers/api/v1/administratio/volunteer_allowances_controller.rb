module Api
  module V1
    module Administratio
      # Audit comptable (priorité 8) — les défraiements forfaitaires, mêmes
      # gestes que l'écran Volontaires : lire, enregistrer (dans le barème),
      # retirer tant que la dépense n'est ni payée ni rapprochée. Écriture
      # réservée aux admins du hub ; un membre ne lit que les siens.
      class VolunteerAllowancesController < BaseController
        before_action :require_admin!, only: %i[create destroy]

        # GET /administratio/volunteer_allowances[?year=&user_id=]
        def index
          scope = admin? ? current_hub.volunteer_allowances : current_hub.volunteer_allowances.where(user: Current.user)
          scope = scope.in_year(params[:year].to_i) if params[:year].present?
          scope = scope.where(user_id: params[:user_id]) if params[:user_id].present?
          render json: VolunteerAllowanceResource.new(scope.includes(:user).order(:on, :id)).serialize
        end

        def show
          scope = admin? ? current_hub.volunteer_allowances : current_hub.volunteer_allowances.where(user: Current.user)
          render json: VolunteerAllowanceResource.new(scope.find(params[:id])).serialize
        end

        def create
          attrs = params.permit(:user_id, :volunteer_name, :volunteer_email, :on, :days, :amount_cents, :special_category, :purpose, :structure_id)
          attrs[:user_id] = current_hub.users.find(attrs[:user_id]).id if attrs[:user_id].present?
          attrs[:structure_id] = current_hub.structures.find(attrs[:structure_id]).id if attrs[:structure_id].present?
          allowance = current_hub.volunteer_allowances.create!(attrs.merge(created_by: Current.user))
          render json: VolunteerAllowanceResource.new(allowance).serialize, status: :created
        end

        def destroy
          allowance = current_hub.volunteer_allowances.find(params[:id])
          return render_error("allowance_paid", :unprocessable_content) unless allowance.destroy
          head :no_content
        end

        private

        def admin? = current_hub.memberships.exists?(user_id: Current.user.id, role: "admin")

        def require_admin!
          render_error("admins_only", :forbidden) unless admin?
        end
      end
    end
  end
end
