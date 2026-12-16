module Api
  module V1
    # Parité interface ↔ API (domaine « reunions ») — LE RÉSUMÉ du compte rendu.
    #
    # ISC-1091 : « Regénérer le résumé » (POST, Nova, un job). Mêmes gardes que
    # l'écran (`ScheduleEntries::RecapSummariesController`), lues sur les MÊMES
    # prédicats du modèle. Traduites : 403 `organizers_only`, 409 `no_minutes`.
    #
    # Michael, 2026-12-16 : le résumé (~150 mots) se lit dans le panneau de
    # l'Agenda, en tête de la page de l'événement et sur la page du type. Une
    # routine quotidienne, tâche planifiée de Claude HORS de l'app (aucun jeton
    # dépensé ici), lit les comptes rendus qui l'attendent (GET) et écrit leur
    # résumé (PATCH, `source: "routine"`). Une personne peut le corriger (PATCH
    # sans `source`) : sa main se signe et la routine ne l'écrase plus.
    class RecapSummariesController < BaseController
      before_action { require_scope!(:projecto) }

      # Les comptes rendus créés ou modifiés depuis `since` (date ou instant,
      # la veille à minuit par défaut, heure de Bruxelles) jusqu'à `before`
      # (facultatif), qui attendent leur résumé, bornés à ce que le porteur du
      # jeton peut voir. Le texte du compte rendu voyage avec, prêt à résumer.
      def index
        since = instant(params[:since]) || Date.yesterday.beginning_of_day
        before = instant(params[:before])
        ids = visible_recordings.where(recordable_type: "ScheduleEntry").select(:recordable_id)
        entries = ScheduleEntry.awaiting_recap_summary(since: since, before: before).where(id: ids)
                               .preload(:meeting_type, :rich_text_minutes, recording: :bucket)
                               .order("action_text_rich_texts.updated_at")
        render json: { since: since.iso8601, recap_summaries: entries.map { |e| a_resumer(e) } }
      end

      def create
        entry = trouver
        return render_error("organizers_only", :forbidden) unless entry.actionable_by?(Current.user)
        return render_error("no_minutes", :conflict) unless entry.minutes?

        MeetingRecapSummaryJob.perform_later(entry.id, Current.user.id)
        render json: { status: "queued" }, status: :accepted
      end

      # `summary` : du texte brut, paragraphes séparés par une ligne vide. Vide =
      # effacer (la routine en réécrira un). 403 `read_only_project`, 409
      # `no_minutes`, 422 `summary_too_long` ; avec `source: "routine"`, 409
      # `summary_by_hand` quand une personne l'a corrigé.
      def update
        raise ActionController::ParameterMissing, :summary unless params.key?(:summary)

        entry = trouver
        return render_read_only_project unless entry.recording.bucket&.writable_by?(Current.user)
        return render_error("no_minutes", :conflict) unless entry.minutes?

        texte = params[:summary].to_s.strip
        if params[:source].to_s == "routine"
          return render_error("summary_by_hand", :conflict) if entry.recap_summary_by_hand?
          return render_error("summary_too_long", :unprocessable_content) if texte.length > ScheduleEntry::RECAP_SUMMARY_MAX
          return render_error("summary_missing", :unprocessable_content) if texte.empty?

          entry.write_recap_summary!(texte)
        else
          entry.write_recap_summary_by_hand!(Current.user, texte)
        end
        render json: { recap_summary: MeetingPageResource.resume(entry.reload) }
      rescue ScheduleEntry::RecapSummaryTooLong
        render_error("summary_too_long", :unprocessable_content)
      end

      private

      def trouver
        visible_recordings.where(recordable_type: "ScheduleEntry").find(params[:recording_id]).recordable
      end

      def instant(valeur)
        return nil if valeur.blank?

        valeur.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? Date.iso8601(valeur.to_s).beginning_of_day : Time.zone.iso8601(valeur.to_s)
      rescue ArgumentError
        raise InvalidDate
      end

      class InvalidDate < StandardError; end
      rescue_from(InvalidDate) { render_error("invalid_date", :bad_request) }

      def a_resumer(entry)
        recording = entry.recording
        { recording_id: recording.id,
          title: recording.title,
          starts_at: entry.starts_at&.iso8601,
          project: recording.bucket&.name,
          meeting_type: entry.meeting_type&.name,
          minutes_updated_at: entry.rich_text_minutes.updated_at.iso8601,
          minutes_text: entry.minutes.to_plain_text.strip,
          current_summary: entry.recap_summary.presence,
          url: "/app/meetings/#{recording.id}" }
      end
    end
  end
end
