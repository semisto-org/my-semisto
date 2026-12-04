module Api
  module V1
    # v2 : « Mes activités » de l'Espace Membre (`MemberActivitiesScreen`), ce
    # que rend l'écran My Semisto `MySemisto::AcademyController#index`. Lecture
    # seule, pour MA fiche membre, tous hubs (aucun X-Hub-Id). Sans fiche
    # membre : 404 `no_member` ; pas membre de l'association : 403
    # `not_a_member`, sauf en prise d'identité, comme la v1. Un jeton doit
    # porter `projecto`.
    class MyActivitiesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        screen = MemberActivitiesScreen.new(Current.user, impersonation: Current.impersonation.present?)
        return render_error("no_member", :not_found) if screen.not_found?
        return render_error("not_a_member", :forbidden) unless screen.allowed?
        render json: { member_activities: screen.as_json }
      end
    end
  end
end
