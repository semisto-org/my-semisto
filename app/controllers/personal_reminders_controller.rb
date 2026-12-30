# « Mes tâches » — cocher (ou décocher) un rappel personnel. Un rappel n'est
# lisible que par son auteur, dans son hub : la recherche est bornée à
# `for_owner`, si bien qu'un identifiant forgé répond 404.
class PersonalRemindersController < ApplicationController
  before_action :require_hub

  def toggle
    PersonalReminder.for_owner(Current.user, current_hub).find(params[:id]).toggle!
    # Même retour que la flèche ↑ et l'archivage : depuis la popup, on revient
    # sur SON contenu — `redirect_back` rendrait la page de fond.
    if params[:popup].present?
      return redirect_to my_tasks_popup_path({ q: params[:q].presence, completed: params[:completed].presence }.compact)
    end

    redirect_back fallback_location: my_tasks_path
  end

  # 2026-10-28 — RANGER un rappel : il devient une to-do de la liste choisie,
  # assignée à soi, et quitte « Mes rappels » (`TaskMove#file_reminder!`).
  def move
    reminder = PersonalReminder.for_owner(Current.user, current_hub).find(params[:id])
    todo = TaskMove.new(user: Current.user, hub: current_hub).file_reminder!(reminder, params[:destination])
    minutes = { "text" => t("my_tasks.move.done_reminder", place: TaskMove.label_for(todo.parent)),
                     "path" => todo_path(todo) }
    revenir(minutes)
  rescue TaskMove::Refused, Project::ReadOnlyAccess, ActiveRecord::RecordInvalid
    revenir({ "text" => t("my_tasks.move.refused"), "refused" => true })
  end

  private

  def revenir(minutes)
    flash[:task_moved] = minutes
    back = { q: params[:q].presence, completed: params[:completed].presence }.compact
    return redirect_to my_tasks_popup_path(back) if params[:popup].present?

    redirect_to my_tasks_path(back)
  end
end
