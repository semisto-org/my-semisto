class ParticipantCategoriesController < ApplicationController
  before_action :require_hub

  def create
    list = visible_recording!("ParticipantList", params[:participant_list_id])
    ParticipantCategory.add_to!(list, creator: Current.user, attributes: tariff_params)
    redirect_to retour_path(list), notice: t("flash.participant_categories.added")
  end

  # Isolation multi-hub : on ne retrouve le tarif que via son Recording dans le hub
  # courant (`in_hub`) → une catégorie d'un autre hub lève RecordNotFound (404).
  def update
    recording = visible_recordings.where(recordable_type: "ParticipantCategory").find_by!(recordable_id: params[:id])
    recording.recordable.update_tariff!(tariff_params)
    redirect_to retour_path(recording.parent), notice: t("flash.participant_categories.updated")
  end

  # 2026-11-04 — supprimer un « autre tarif » : il part à la corbeille du projet
  # (restaurable). Refusé, avec la raison, s'il est le prix de base ou s'il porte
  # des inscriptions ou un pack.
  def destroy
    recording = visible_recordings.where(recordable_type: "ParticipantCategory").find_by!(recordable_id: params[:id])
    category = recording.recordable
    blocker = category.removal_blocker
    if blocker
      reason, count = blocker
      redirect_to retour_path(recording.parent), alert: t("flash.participant_categories.not_removable.#{reason}", count: count, label: category.label)
    else
      recording.trash!
      redirect_to retour_path(recording.parent), notice: t("flash.participant_categories.trashed", label: category.label)
    end
  end

  private

  # Les tarifs se règlent depuis « Réglages de la formation » (section Prix) : on y
  # revient. Un tarif d'une liste hors formation retombe sur la liste.
  def retour_path(list_recording)
    activity = list_recording.bucket
    activity.respond_to?(:academy?) && activity.academy? ? edit_project_training_path(activity, anchor: "activity-price") : participant_list_path(list_recording)
  end

  def tariff_params = params.require(:participant_category).permit(*ParticipantCategory::TARIFF_FIELDS)
end
