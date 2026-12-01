module Public
  # Academio (2026-10-19) — LE FORMULAIRE D'AVIS de l'email « Comment c'était ? »,
  # sans connexion : un inscrit note la séance (1–5), dit s'il la recommande et
  # laisse un commentaire. Chemin d'ÉCRITURE dédié, comme le paiement en ligne.
  #
  # La sécurité tient au jeton signé (SessionFeedback.public_token : un inscrit,
  # une séance, 90 jours) et au CSRF du formulaire. Les règles de l'avis (séance
  # commencée, note, recommandation, un seul avis) sont celles de My Semisto :
  # MySemisto::FeedbackSubmission, avec le contact de l'inscrit comme auteur.
  class SessionFeedbacksController < ActionController::Base
    layout "public"
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_target

    def show
      @feedback = existing_feedback
    end

    def create
      result = MySemisto::FeedbackSubmission.call(
        activity: @activity, contact: @participant.contact, session_id: @session.id,
        rating: params[:rating], would_recommend: params[:would_recommend], comment: params[:comment]
      )
      return redirect_to(public_session_feedback_path(params[:token])) if result.ok? || result.status == :conflict

      flash.now[:alert] = result.message
      render :show, status: result.status
    end

    private

    def load_target
      @participant, @session = SessionFeedback.from_public_token(params[:token])
      @activity = @participant&.recording&.bucket
      head :not_found unless @participant&.contact && @activity && @session.recording&.bucket_id == @activity.id
    end

    def existing_feedback
      SessionFeedback.find_by(schedule_entry_id: @session.id, contact_id: @participant.contact_id)
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
