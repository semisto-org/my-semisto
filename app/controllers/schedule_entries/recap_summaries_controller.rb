module ScheduleEntries
  # ISC-1091 (#1173) — « REGÉNÉRER LE RÉSUMÉ », depuis le menu ··· de la fiche.
  #
  # Ressource SINGULIÈRE et `create` seulement : une réunion a UN résumé, il n'y
  # a rien à lire ici (il se lit sur « La dernière fois » de l'édition suivante)
  # ni à défaire — re-rédiger le compte rendu le régénère tout seul.
  #
  # La garde est celle de TOUS les gestes de réunion — `actionable_by?`, qui
  # passe par `organized_by?` et son repli du #1010. Elle est ici et pas au
  # modèle parce que `write_recap_summary!` est une écriture de SERVICE, appelée
  # par deux jobs hors requête : lui poser une garde d'organisateur bloquerait
  # Nova elle-même.
  class RecapSummariesController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    def create
      return renvoyer(alert: t("meeting_recap.resume_erreur_organisateur")) unless @entry.actionable_by?(Current.user)
      return renvoyer(alert: t("meeting_recap.resume_erreur_sans_cr")) unless @entry.minutes?

      MeetingRecapSummaryJob.perform_later(@entry.id, Current.user.id)
      renvoyer(notice: t("meeting_recap.resume_demande"))
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def renvoyer(notice: nil, alert: nil)
      redirect_to schedule_entry_path(@recording), notice: notice, alert: alert
    end
  end
end
