module Api
  module V1
    # Parité interface ↔ API (domaine « reunions ») — ISC-1091, « REGÉNÉRER LE
    # RÉSUMÉ » que « La dernière fois » racontera à l'édition suivante.
    #
    # Mêmes gardes que l'écran (`ScheduleEntries::RecapSummariesController`),
    # lues sur les MÊMES prédicats du modèle — elles vivent au contrôleur et non
    # au modèle parce que `write_recap_summary!` est une écriture de service
    # appelée par des jobs hors requête. Traduites : 403 `organizers_only`, 409
    # `no_minutes` (rien à résumer). Le job est le même ; 202 `queued`.
    class RecapSummariesController < BaseController
      before_action { require_scope!(:projecto) }

      def create
        entry = visible_recordings.where(recordable_type: "ScheduleEntry").find(params[:recording_id]).recordable
        return render_error("organizers_only", :forbidden) unless entry.actionable_by?(Current.user)
        return render_error("no_minutes", :conflict) unless entry.minutes?

        MeetingRecapSummaryJob.perform_later(entry.id, Current.user.id)
        render json: { status: "queued" }, status: :accepted
      end
    end
  end
end
