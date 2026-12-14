module ScheduleEntries
  # T10 Réunions (ISC-833, #997) — PLANIFIER LA PROCHAINE.
  #
  # Ce qui referme la boucle : une réunion terminée en appelle une autre, et
  # tout ce qui doit repartir repart — le type (donc la lignée, donc « La
  # dernière fois » de la prochaine édition), le lieu, les organisateurs et les
  # participants. **La DATE reste VIDE** : décision explicite de Michael, et le
  # cœur du geste. Proposer « dans trois mois » serait inventer un jour que
  # personne n'a choisi, et la moitié des éditions naîtraient au mauvais moment
  # parce que la valeur était déjà là.
  #
  # Aucune création ici : cette action MONTE le composer d'événement, prégarni.
  # La création reste `ScheduleEntriesController#create`, une seule porte pour
  # une seule chose (et donc une seule garde d'accès, un seul câblage de spine,
  # un seul jeu de notifications). Le titre par défaut est le NOM DU TYPE et
  # non le titre de l'édition qu'on quitte : « Semisto Day — automne » recopié
  # tel quel serait faux dès le premier caractère.
  #
  # Ce qui n'est PAS repris ici, et pourquoi : les actions restées ouvertes. Ce
  # n'est pas un oubli — T6 les reprend déjà, du bon côté (« La dernière fois »
  # de la nouvelle édition), au moment où quelqu'un les regarde. Les recopier à
  # la création les ferait exister en double.
  class NextEditionsController < ApplicationController
    include RedirigeEvenementVersReact

    before_action :require_hub
    before_action :set_entry

    def new
      # Deux refus, une seule phrase : sans type, il n'y a pas d'édition
      # suivante à planifier (le lien n'existe pas) ; avant la fin, la question
      # ne se pose pas encore (D9 — la réunion se termine à la main).
      # ISC-1042 (#1161) — une édition ANNULÉE n'appelle pas la suivante : elle
      # n'a pas eu lieu. Troisième refus, même phrase.
      unless @entry.meeting_type && @entry.meeting_ended? && !@entry.cancelled?
        redirect_to schedule_entry_path(@recording), alert: t("flash.schedule_entries.next_edition_unavailable") and return
      end

      # Le composer React (`/app/events/new?next_from=`) se prégarnit de cette édition (type, lieu, personnes, date vide) :
      # il l'exige terminée, non annulée ET écrite par la personne dans le projet, et le calendrier cible doit être
      # l'un des siens (sinon il retomberait sur l'Agenda du hub). Sinon la page v1 reste servie.
      return if prochaine_edition_en_react? && redirige_evenement_vers_react(@recording, target_project_id: @recording.bucket_id)

      @schedule = @recording.parent
      @members = @schedule.bucket.people_candidates
      @entry_suivante = ScheduleEntry.new(meeting_type: @entry.meeting_type,
                                          location: @entry.location,
                                          all_day: @entry.all_day)
      @organizers = @entry.organizers.to_a
      @participants = @entry.participants.to_a
    end

    private

    def prochaine_edition_en_react?
      @recording.bucket.writable_by?(Current.user) &&
        Project.calendar_targets_for(Current.user, current_hub).exists?(id: @recording.bucket_id)
    end

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end
  end
end
