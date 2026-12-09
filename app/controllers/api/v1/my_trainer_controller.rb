module Api
  module V1
    # v2 : l'Espace formateur de My Semisto (`TrainerSpaceScreen`,
    # `TrainerActivityScreen`), ce que rend `MySemisto::TrainerController`.
    # Pour MA fiche membre, tous hubs (aucun X-Hub-Id). Sans fiche membre :
    # 404 `no_member` ; pas membre de l'association : 403 `not_a_member`, sauf
    # en prise d'identité ; pas formateur : 404 `not_a_trainer` ; une activité
    # que je n'anime pas : 404, jamais 403. Un jeton doit porter `projecto`.
    # Lecture seule : les gestes (dépôt, retrait, album) passent par
    # `/my/activities/{id}/…`, les mêmes que la fiche.
    class MyTrainerController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }

      def index
        screen = TrainerSpaceScreen.new(current_member, impersonation: impersonation?)
        return render_error("no_member", :not_found) if screen.not_found?
        return render_error("not_a_member", :forbidden) unless screen.allowed?
        return render_error("not_a_trainer", :not_found) unless screen.trainer?

        render json: { trainer_space: screen.as_json }
      end

      def show
        screen = TrainerSpaceScreen.new(current_member, impersonation: impersonation?)
        return render_error("no_member", :not_found) if screen.not_found?
        return render_error("not_a_member", :forbidden) unless screen.allowed?

        activity = MySemisto::TrainerActivities.for(screen.member).find(params[:id].to_s[/\A\d+\z/])
        return render_not_found unless activity

        render json: { trainer_activity: TrainerActivityScreen.new(screen.member, activity, impersonation: impersonation?).as_json }
      end

      private

      def impersonation? = impersonating?
    end
  end
end
