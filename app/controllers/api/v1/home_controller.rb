module Api
  module V1
    # v2, l'accueil unique : cinq blocs (agir, semaine, projets, hub, toi),
    # tous hubs fusionnés. La règle de chaque bloc vit dans `Accueil::Personnel`.
    # Open to the portal session as well: team blocks stay nil without a User;
    # member-space blocks (hub, toi, invitation) read for enrollment hubs.
    # The token goes along: what a projecto screen guards (video link in the
    # notes, Playbook, Marketplace) is read only for a hub where it carries it.
    class HomeController < BaseController
      serves_member_session!

      def show
        actor = member_session? ? Current.member : Current.user
        render json: { home: Accueil::Personnel.new(actor, token: @current_api_token, impersonation: impersonating?).as_json }
      end
    end
  end
end
