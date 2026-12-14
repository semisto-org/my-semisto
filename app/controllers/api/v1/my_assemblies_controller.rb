module Api
  module V1
    # v2 : la fiche d'une Assemblée Générale de l'espace membre
    # (`/app/member/assemblies/:id`), jumelle de l'écran My Semisto
    # `MySemisto::AssembliesController#show` :
    #   GET /my/assemblies/:id → date, titre, ordre du jour, documents
    #
    # Lecture seule, comme la v1 : l'AG n'a côté membre ni inscription, ni
    # procuration, ni vote (ils se passent en séance). Aucun geste n'engage la
    # personne ici, donc ni `require_screen!` ni refus en prise d'identité.
    # Mêmes règles d'accès que `my/membership` : 404 `no_member` sans fiche,
    # 403 `not_a_member` hors association (sauf prise d'identité), puis 404
    # `not_found` opaque pour une AG hors de ses périodes d'effectif ou d'un
    # autre hub. Un jeton doit porter `projecto`.
    class MyAssembliesController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_member

      def show
        screen = MemberAssemblyScreen.find(@member, params[:id])
        return render_error("not_found", :not_found) unless screen

        render json: { member_assembly: screen }
      end

      private

      def load_member
        @member = current_member
        return render_error("no_member", :not_found) unless @member
        render_error("not_a_member", :forbidden) unless impersonating? || @member.asbl_member?
      end
    end
  end
end
