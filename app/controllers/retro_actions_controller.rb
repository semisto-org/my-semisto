# Étape 4 — une action décidée devient une tâche du projet (2026-10-27), avec
# son responsable et son échéance. Trois au plus, comme le veut la trame.
class RetroActionsController < ApplicationController
  before_action :require_hub

  def create
    recording = visible_recording!("Retrospective", params[:retrospective_id])
    retro = recording.recordable
    p = params.require(:retro_action).permit(:title, :due_on, assignee_ids: [])
    if retro.actions_full?
      flash[:alert] = t("retrospectives.flash.actions_full", count: Retrospective::MAX_ACTIONS)
    elsif p[:title].blank?
      flash[:alert] = t("retrospectives.flash.action_title_required")
    else
      retro.add_action!(title: p[:title], due_on: p[:due_on], assignee_ids: p[:assignee_ids], creator: Current.user)
      flash[:notice] = t("retrospectives.flash.action_added")
    end
    redirect_to retrospective_path(recording, step: "decisions")
  end
end
