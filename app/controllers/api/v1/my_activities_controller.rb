module Api
  module V1
    # v2 : « Mes activités » de l'Espace Membre et la fiche d'une activité
    # (`MemberActivitiesScreen`, `MemberActivityScreen`), ce que rendent les
    # écrans My Semisto `MySemisto::AcademyController#index` et `#show`.
    # Lecture seule, pour MA fiche membre, tous hubs (aucun X-Hub-Id). Sans
    # fiche membre : 404 `no_member` ; pas membre de l'association : 403
    # `not_a_member`, sauf en prise d'identité, comme la v1. Une activité qui
    # ne m'est pas accessible : 404, jamais 403 (le portail est opaque). Un
    # jeton doit porter `projecto`. Le seul geste porté : l'avis sur une session.
    class MyActivitiesController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :load_activity, only: %i[show feedback]
      before_action :refuse_impersonation!, only: %i[feedback]

      def index
        screen = MemberActivitiesScreen.new(Current.user, impersonation: impersonation?)
        return render_error("no_member", :not_found) if screen.not_found?
        return render_error("not_a_member", :forbidden) unless screen.allowed?
        render json: { member_activities: screen.as_json }
      end

      def show
        render json: { member_activity: screen_for(@activity).as_json }
      end

      # L'avis d'un·e inscrit·e sur une session commencée (`SessionFeedbacksController#create`) :
      # les règles et leurs statuts sont ceux de `MySemisto::FeedbackSubmission`. Qui n'est
      # pas inscrit·e ne voit pas ce geste : 404, comme la v1. En prise d'identité, refusé.
      def feedback
        return render_not_found unless MySemisto::ActivityRights.for(@member, @activity).registered?
        result = MySemisto::FeedbackSubmission.call(
          activity: @activity, member: @member, session_id: params[:session_id].to_s[/\A\d+\z/],
          rating: params[:rating], would_recommend: params[:would_recommend], comment: params[:comment].is_a?(String) ? params[:comment].first(5000) : nil
        )
        unless result.ok?
          code = { unprocessable_entity: :unprocessable_content }.fetch(result.status, result.status)
          return render_error(feedback_error_code(result.message), code, message: result.message)
        end
        render json: { member_activity: screen_for(@activity).as_json, notice: result.message }, status: :created
      end

      private

      def screen_for(activity)
        MemberActivityScreen.new(@member, activity, impersonation: impersonation?, screen: @current_api_token.is_a?(SessionApiToken))
      end

      def load_activity
        member = Current.user.member
        return render_error("no_member", :not_found) unless member
        return render_error("not_a_member", :forbidden) unless impersonation? || member.asbl_member?
        @member = member
        @activity = MySemisto::AccessibleActivities.for(member).find(params[:id].to_s[/\A\d+\z/])
        render_not_found unless @activity
      end

      FEEDBACK_ERRORS = %w[invalid_session future_session invalid_rating recommend_required duplicate].freeze

      # Le code nommé d'un refus (`FeedbackSubmission` ne rend que sa phrase).
      def feedback_error_code(message)
        FEEDBACK_ERRORS.find { I18n.t("my_semisto.academy.feedback.errors.#{_1}") == message } || "invalid"
      end

      def refuse_impersonation!
        return if performed? || !impersonation?
        render_error("impersonation_refused", :forbidden, message: I18n.t("my_semisto.academy.impersonation_refused"))
      end

      def impersonation? = Current.impersonation.present?
    end
  end
end
