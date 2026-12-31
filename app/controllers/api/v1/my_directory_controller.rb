module Api
  module V1
    # v2 : l'annuaire de l'Espace Membre (`MemberDirectory`), ce que rendent les
    # écrans My Semisto `MySemisto::DirectoryController#show` et `#member`.
    # Lecture seule, tous hubs (l'annuaire est celui de l'association).
    # Sans fiche membre : 404 `no_member` ; pas membre de l'association : 403
    # `not_a_member` (la v1 renvoie vers les designs), sauf en prise d'identité.
    # Une fiche hors de l'annuaire (opt-out ou inexistante) : 404, même par URL
    # directe. Un jeton doit porter `projecto`, comme l'accueil et les Semos.
    class MyDirectoryController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_directory

      def index
        render json: { directory: @directory.as_json }
      end

      def show
        record = @directory.record_sheet(params[:id])
        return render_not_found if record.nil?
        render json: { member: record }
      end

      private

      def load_directory
        return if performed?
        @directory = MemberDirectory.new(member_actor, impersonation: impersonating?)
        return render_error("no_member", :not_found) if @directory.missing_record?
        render_error("not_a_member", :forbidden) unless @directory.allowed_member?
      end
    end
  end
end
