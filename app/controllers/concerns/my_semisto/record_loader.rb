module MySemisto
  # Charge TOUTES les données de la fiche activité (session vedette, timeline,
  # documents, feedback membre, covoiturage, trombinoscope) dans des ivars, et sait
  # RE-RENDRE la fiche avec un code de statut. Partagé par la lecture (AcademyController)
  # et les écritures membre (SessionFeedbacks/Carpooling) qui, en cas d'erreur de
  # validation, ré-affichent la fiche avec le bon statut (422/409) + un flash.
  module RecordLoader
    extend ActiveSupport::Concern

    private

    def load_record(activity)
      @activity   = activity
      @rights     = MySemisto::ActivityRights.for(current_member, activity)
      @sessions   = MySemisto::AcademySessions.for(activity)
      @dated_sessions = @sessions.select { |r| r.recordable.starts_at.present? }
      @featured   = featured_session
      @past_count = @dated_sessions.count { |r| helpers.my_semisto_session_state(r.recordable) == :past }

      documents = MySemisto::ActivityDocuments.for(activity)
      @documents_by_session = documents.group_by(&:schedule_entry_id)
      @general_documents = @documents_by_session[nil] || []

      load_member_extras
    end

    # ISC-270/272/273/275 — surcouche membre de la fiche.
    def load_member_extras
      @my_participant = nil
      @my_feedbacks   = {}
      @carpooling     = { drivers: [], seekers: [] }

      if @rights.registered?
        @my_participant = MySemisto::MemberParticipant.for(current_member, @activity)
        if (contact = @my_participant&.contact)
          session_ids = @sessions.map { |r| r.recordable.id }
          @my_feedbacks = SessionFeedback.where(schedule_entry_id: session_ids, contact_id: contact.id)
                                         .index_by(&:schedule_entry_id)
        end
        @carpooling = MySemisto::CarpoolingParticipants.for(@activity, exclude: @my_participant)
      end

      @directory_participants =
        @activity.share_participant_directory ? MySemisto::ActivityParticipants.for(@activity) : nil
    end

    # Session vedette : l'unique session (même passée), sinon la prochaine non passée
    # (au plus tôt), sinon la plus récente des passées.
    def featured_session
      return @sessions.first if @sessions.one?

      now = Time.current
      # ISC-1038 (#1161) — une séance ANNULÉE n'est jamais « la prochaine » : la
      # mettre en vedette enverrait tout le monde à une date qui n'existe plus.
      not_past = @dated_sessions.reject do |r|
        %i[past cancelled].include?(helpers.my_semisto_session_state(r.recordable, now))
      end
      return not_past.min_by { |r| r.recordable.starts_at } if not_past.any?

      @dated_sessions.max_by { |r| r.recordable.starts_at } || @sessions.first
    end

    def render_record(status:)
      render template: "my_semisto/academy/show", status: status
    end

    # L'activité si (et seulement si) elle est accessible au membre — sinon 404 opaque.
    def accessible_activity
      MySemisto::AccessibleActivities.for(current_member).find(params[:activity_id]) or
        raise ActiveRecord::RecordNotFound
    end

    def record_path(activity) = my_semisto_path("/academy/#{activity.id}")
  end
end
