module ParticipantLists
  # LA CLÔTURE DU BILAN D'UNE FORMATION (2026-10-07) — le geste qui fige la
  # contribution au pot commun. Clôturer : admin du hub, ou grant `academio` /
  # `administratio` (ceux qui valident les dépenses). Rouvrir : admin du hub.
  # La garde d'accès reste celle de la sous-page « Bilan » : la visibilité du
  # recording, un 404 pour tout le reste.
  class FinanceClosingsController < ApplicationController
    before_action :require_hub
    before_action :set_contribution

    def create
      unless @contribution.closable_by?(Current.user, current_hub)
        return redirect_to participant_list_finances_path(@list), alert: t("training.finances.contribution.flash.forbidden")
      end

      @contribution.close!(by: Current.user)
      redirect_to participant_list_finances_path(@list), notice: t("training.finances.contribution.flash.closed")
    rescue PoleContribution::AlreadyClosed, PoleContribution::NotApplicable
      redirect_to participant_list_finances_path(@list), alert: t("training.finances.contribution.flash.not_closable")
    end

    def destroy
      unless @contribution.reopenable_by?(Current.user, current_hub)
        return redirect_to participant_list_finances_path(@list), alert: t("training.finances.contribution.flash.forbidden")
      end

      @contribution.reopen!
      redirect_to participant_list_finances_path(@list), notice: t("training.finances.contribution.flash.reopened")
    end

    private

    def set_contribution
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless activity.academy?

      @contribution = Academio::ActivityFinancialReport.for(activity).contribution
    end
  end
end
