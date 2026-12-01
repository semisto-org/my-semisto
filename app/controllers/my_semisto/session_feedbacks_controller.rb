module MySemisto
  # ISC-270 — soumission d'un AVIS de séance par un membre INSCRIT (parité legacy).
  # Réservé aux inscrits : un formateur non inscrit → 404 opaque (canGiveFeedback false,
  # AC-11). Les règles métier (séance de l'activité, séance passée/en cours, note 1–5,
  # recommandation requise, doublon) vivent dans MySemisto::FeedbackSubmission et se
  # traduisent en statuts (422/409) — la fiche est ré-affichée avec le flash d'erreur.
  class SessionFeedbacksController < BaseController
    before_action :require_asbl_member!
    include MySemisto::FicheLoader

    def create
      activity = accessible_activity
      return head(:not_found) unless MySemisto::ActivityRights.for(current_member, activity).registered?

      result = MySemisto::FeedbackSubmission.call(
        activity: activity, member: current_member, session_id: params[:session_id],
        rating: params[:rating], would_recommend: params[:would_recommend], comment: params[:comment]
      )

      if result.ok?
        redirect_to fiche_path(activity), notice: result.message
      else
        load_fiche(activity)
        flash.now[:alert] = result.message
        render_fiche(status: result.status)
      end
    end
  end
end
