module ParticipantLists
  # LA SOUS-PAGE « RETOURS DE SÉANCE » DE L'OUTIL FORMATION (epic #1013, phase 2 ;
  # ISC-842).
  #
  # Les retours se lisaient et se saisissaient dans la lentille Academio, dans un
  # autre shell : pour noter la séance qu'il venait d'animer, le coordinateur
  # sortait de son projet. Ils décrivent pourtant une séance de CETTE formation —
  # ils appartiennent à l'outil, comme le Bilan, les Documents et les Emails.
  #
  # `SessionFeedback` est un recordable project-scopé : chaque retour est composé
  # via la spine (`Recording.compose!`, bucket = l'activité, parent = la séance
  # notée), donc hérite de toute la couche partagée (activité, corbeille,
  # recherche, API…). Rien de tout cela ne bouge : seul l'écran change de shell.
  #
  # La garde est celle de la spine — `visible_recording!` : appartenance au projet,
  # isolation de hub, un 404 pour tout le reste. Aucun `InterfaceGrant` (ISC-838).
  #
  # La SOUMISSION PAR LE MEMBRE (auteur lié, unicité séance × participant) est la
  # Phase 9 — HORS PÉRIMÈTRE.
  class SessionFeedbacksController < ApplicationController
    before_action :require_hub
    before_action :set_list

    # Retours groupés par séance + formulaire de saisie (note, commentaire,
    # recommandation, séance choisie parmi les séances de la formation).
    def index
      @session_recs = session_recordings.to_a
      @feedbacks_by_session = visible_recordings.active
                                                .where(recordable_type: "SessionFeedback", bucket_id: @activity.id)
                                                .includes(recordable: :contact)
                                                .order(created_at: :desc)
                                                .to_a
                                                .group_by { |rec| rec.recordable.schedule_entry_id }
    end

    def create
      entry = session_recording(params.require(:schedule_entry_recording_id)).recordable
      attrs = feedback_params

      # Recordable validé AVANT composition : compose! traverse un `belongs_to` autosave
      # qui ne propage pas proprement une note hors barème (1–5) — on tranche ici.
      feedback = SessionFeedback.new(
        schedule_entry: entry,
        rating: attrs[:rating],
        comment: attrs[:comment].to_s,
        would_recommend: recommend_value(attrs[:would_recommend])
      )
      if feedback.valid?
        Recording.compose!(
          bucket: @activity, creator: Current.user, parent: entry.recording,
          recordable: feedback, title: t("training.feedbacks.record_title", session: entry.recording.title)
        )
        redirect_to sous_page_path, notice: t("flash.training_session_feedbacks.created")
      else
        redirect_to sous_page_path, alert: feedback.errors.full_messages.to_sentence
      end
    end

    private

    def set_list
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      # Un outil Participants posé sur un cercle n'a pas de séances à noter : la
      # sous-page n'existe que pour une activité `kind: academy`.
      raise ActiveRecord::RecordNotFound unless @activity.academy?
    end

    # Séances de la formation (ScheduleEntry datées) — ordre chrono, le même que la
    # page de l'outil : on retrouve ses repères d'un écran à l'autre.
    def session_recordings
      visible_recordings.active
                        .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                        .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                        .where("se.starts_at IS NOT NULL")
                        .order(Arel.sql("se.starts_at ASC"))
                        .preload(:recordable)
    end

    # Une seule séance à noter — re-scopée hub ET activité (anti-fuite inter-hubs/activités).
    def session_recording(id)
      visible_recordings.active
                        .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id).find(id)
    end

    def feedback_params
      params.require(:session_feedback).permit(:rating, :comment, :would_recommend)
    end

    # Case à cocher : "1"/"0"/"" → true / false / nil (non renseigné).
    def recommend_value(raw)
      return nil if raw.nil? || raw == ""
      ActiveModel::Type::Boolean.new.cast(raw)
    end

    def sous_page_path = participant_list_session_feedbacks_path(@list)
  end
end
