module Api
  module V1
    # v2 : la quête du Welcome Day, côté admins (`/app/member/missions/welcome`),
    # jumelle de `MySemisto::WelcomeQuestController` : les membres du hub et leurs
    # trois pas, et le geste « A rencontré l'équipe ». Réservé aux admins d'un hub
    # de la personne (404 pour tout autre, comme la v1). Pointer une rencontre
    # peut donner le badge Semeur : geste de l'écran seul (`require_screen!`),
    # refusé en prise d'identité (403 `impersonation_refused`).
    class MyWelcomeDayController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include MyMissionsAccess

      before_action :require_admin!
      before_action :refuse_impersonation!, :require_screen!, only: :met

      def show
        render json: { welcome_day: @missions.welcome_day(params[:q]) }
      end

      def met
        target = @missions.welcome_member(params[:member_id])
        return render_not_found unless target
        notice = @missions.meet!(target)
        render json: { welcome_day: @missions.welcome_day(params[:q]), notice: notice }
      end
    end
  end
end
