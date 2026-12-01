module Api
  module V1
    module Academio
      # CLÔTURER LE BILAN D'UNE ACTIVITÉ (2026-10-07) — le miroir de
      # `ParticipantLists::FinanceClosingsController`, mêmes droits : clôturer
      # = admin du hub ou grant `academio`/`administratio` ; rouvrir = admin.
      # Répond le bilan de l'activité (`finances`), contribution comprise.
      class ActivityClosingsController < BaseController
        before_action :set_report

        def create
          contribution = @report.contribution
          return render_error("not_applicable", :unprocessable_content) unless contribution.applicable?
          return render_error("already_closed", :conflict) if contribution.closed?
          return render_error("forbidden", :forbidden) unless contribution.closable_by?(Current.user, current_hub)

          contribution.close!(by: Current.user)
          render json: { finances: @report.to_h }, status: :created
        rescue PoleContribution::AlreadyClosed
          render_error("already_closed", :conflict)
        end

        def destroy
          contribution = @report.contribution
          return render_error("not_closed", :unprocessable_content) unless contribution.closed?
          return render_error("forbidden", :forbidden) unless contribution.reopenable_by?(Current.user, current_hub)

          contribution.reopen!
          render json: { finances: @report.to_h }
        end

        private

        def set_report
          @report = ::Academio::ActivityFinancialReport.for(hub_academy_projects.find(params[:activity_id]))
        end
      end
    end
  end
end
