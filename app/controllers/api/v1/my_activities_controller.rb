module Api
  module V1
    # v2 : « Mes activités » de l'Espace Membre et la fiche d'une activité
    # (`MemberActivitiesScreen`, `MemberActivityScreen`), ce que rendent les
    # écrans My Semisto `MySemisto::AcademyController#index` et `#show`.
    # Lecture seule, pour MA fiche membre, tous hubs (aucun X-Hub-Id). Sans
    # fiche membre : 404 `no_member` ; pas membre de l'association : 403
    # `not_a_member`, sauf en prise d'identité, comme la v1. Une activité qui
    # ne m'est pas accessible : 404, jamais 403 (le portail est opaque). Un
    # jeton doit porter `projecto`.
    class MyActivitiesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        screen = MemberActivitiesScreen.new(Current.user, impersonation: impersonation?)
        return render_error("no_member", :not_found) if screen.not_found?
        return render_error("not_a_member", :forbidden) unless screen.allowed?
        render json: { member_activities: screen.as_json }
      end

      def show
        member = Current.user.member
        return render_error("no_member", :not_found) unless member
        return render_error("not_a_member", :forbidden) unless impersonation? || member.asbl_member?
        activity = MySemisto::AccessibleActivities.for(member).find(params[:id].to_s[/\A\d+\z/])
        return render_not_found unless activity
        render json: { member_activity: MemberActivityScreen.new(member, activity, screen: @current_api_token.is_a?(SessionApiToken)).as_json }
      end

      private

      def impersonation? = Current.impersonation.present?
    end
  end
end
