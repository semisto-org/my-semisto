module Api
  module V1
    # v2 : l'accueil de l'Espace Membre (`AccueilMembre`), ce que rend l'écran
    # My Semisto `MySemisto::DashboardController#show`. Seulement le sien : la
    # fiche membre de la personne connectée, tous hubs, comme le portail.
    # Sans fiche membre : 404 `no_member`. Un jeton doit porter `projecto`,
    # comme la marketplace et les Semos.
    #
    # Les deux gestes de l'invitation à l'annuaire sont ceux de la v1
    # (`MySemisto::DirectoryController#join` et `#snooze`) : figurer dans
    # l'annuaire, ou faire taire l'invitation un mois.
    class MyMemberHomesController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :load_accueil

      def show
        render json: { member_home: @accueil.as_json }
      end

      def join_directory
        @accueil.member.update!(visible_in_directory: true)
        render json: { member_home: AccueilMembre.new(Current.user).as_json }
      end

      def snooze_directory_invite
        @accueil.member.update!(directory_invite_snoozed_at: Time.current)
        render json: { member_home: AccueilMembre.new(Current.user).as_json }
      end

      private

      def load_accueil
        return if performed?
        @accueil = AccueilMembre.new(Current.user)
        render_error("no_member", :not_found) if @accueil.introuvable?
      end
    end
  end
end
