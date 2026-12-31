module Api
  module V1
    # v2 : « Mon herbier » de l'Espace Membre (`MemberHerbarium`), ce que rend
    # l'écran My Semisto `MySemisto::HerbariumController#show`. Lecture seule,
    # pour MA fiche membre, tous hubs. Sans fiche membre : 404 `no_member` ; pas
    # membre de l'association : 403 `not_a_member`, sauf en prise d'identité,
    # comme la v1. Un jeton doit porter `projecto`.
    class MyHerbariaController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }

      def show
        herbarium = MemberHerbarium.new(member_actor, impersonation: impersonating?)
        return render_error("no_member", :not_found) if herbarium.missing_record?
        return render_error("not_a_member", :forbidden) unless herbarium.allowed_member?
        render json: { herbarium: herbarium.as_json }
      end
    end
  end
end
