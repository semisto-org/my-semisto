module ParticipantLists
  # 2026-10-24 — LE RATTRAPAGE : une personne inscrite APRÈS un email écrit aux
  # participant·es ne l'a pas reçu. L'onglet « Emails » la signale ; d'ici, on
  # lui renvoie tout ce qu'elle a manqué (`create`), ou on écarte la proposition
  # (`destroy`). `:id` / `participant_id` = recording du participant.
  class CatchUpsController < ApplicationController
    before_action :require_hub
    before_action :load_participant

    def create
      count = Academio::TrainingMessages.catch_up!(@activity, @participant)
      redirect_to participant_list_emails_path(@list),
                  notice: t("training_messages.catch_up.sent", count: count, name: @participant.contact&.display_name)
    rescue GmailAcademy::Error, Net::SMTPError, IOError, SystemCallError => e
      Rails.error.report(e, handled: true)
      redirect_to participant_list_emails_path(@list), alert: t("training_messages.catch_up.failed", error: e.message.truncate(200))
    end

    def destroy
      Academio::TrainingMessages.dismiss_catch_up!(@activity, @participant)
      redirect_to participant_list_emails_path(@list), notice: t("training_messages.catch_up.dismissed")
    end

    private

    def load_participant
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?
      raise Project::ReadOnlyAccess, @activity unless @activity.writable_by?(Current.user)

      id = params[:id] || params[:participant_id]
      @participant = visible_recordings.active.where(recordable_type: "Participant", bucket_id: @activity.id).find(id).recordable
    end
  end
end
