module Api
  module V1
    # v2 : « Mes Semos » en lecture (`MySemos`), comme l'écran My Semisto : le
    # portefeuille du membre quel que soit le hub de la session (il est global,
    # domicilié dans un hub), ou l'invitation à l'activer, ou « pas encore
    # ouverts ». Seulement le sien (D13). Réservé aux membres de l'association,
    # comme le portail (`require_asbl_member!`). Rien ne s'écrit : activer,
    # accepter la charte, envoyer et acheter restent des gestes de la v1.
    class MySemosController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      ENTRIES_LIMIT = 200

      before_action :load_semos

      def show
        render json: { my_semos: @semos.as_json }
      end

      def entries
        # Un `limit` absent ou qui n'est pas un nombre vaut la page par défaut.
        limit = params[:limit].to_s.match?(/\A\d+\z/) ? params[:limit].to_i.clamp(1, ENTRIES_LIMIT) : 50
        offset = [ params[:offset].to_i, 0 ].max
        statement = @semos.statement(limit: limit, offset: offset)
        return render_error("no_wallet", :not_found) unless statement
        render json: { my_semos_entries: statement }
      end

      private

      def load_semos
        return if performed?
        @semos = MySemos.new(member_actor)
        render_error("asbl_members_only", :forbidden) if @semos.reserve?
      end
    end
  end
end
