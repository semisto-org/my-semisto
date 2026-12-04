module Api
  module V1
    # ISC-378 — « qu'est-ce que j'ai le droit de faire ici ». La commande
    # `terranova me` (et `auth status`) lit tout ici en un appel : identité,
    # hubs et rôle par hub, grants d'interface, et les scopes EFFECTIFS du
    # jeton courant (portés ∩ droits réels — la matière d'ISC-372).
    class MeController < BaseController
      def show
        user = Current.user
        render json: {
          me: {
            id: user.id,
            # #1063 (ISC-968 c) — `name` reste le NOM COMPLET. `display_name` rend
            # désormais le prénom : le brancher ici ferait lire « Michael » à
            # terranova-cli et à tout script existant là où il lisait « Michael
            # Brasseur », sans qu'aucune requête n'échoue. Les deux moitiés sont
            # AJOUTÉES à côté, elles ne remplacent rien.
            name: user.full_name,
            first_name: user.first_name,
            last_name: user.last_name,
            email: user.email_address,
            secondary_emails: user.member ? user.member.secondary_emails.confirmed.pluck(:email) : [], # 2026-10-21
            kind: user.kind,
            current_hub: { id: Current.hub.id, name: Current.hub.name },
            hubs: user.memberships.includes(:hub).map { |m|
              { id: m.hub_id, name: m.hub.name, role: m.role, default: m.hub_id == current_api_token.hub_id }
            },
            # Comme l'interrupteur « Membre / Hub » de la v1 (`Cadre::Navigation#interrupteur?`) :
            # l'entrée « Espace membre » n'apparaît qu'à qui a une porte sur le portail.
            espace_membre: user.member&.portal_reachable? == true,
            grants: InterfaceGrant.where(user: user).where(hub: [ Current.hub, nil ]).pluck(:interface).sort,
            token: {
              name: current_api_token.name,
              hub_id: current_api_token.hub_id,
              scopes_carried: Array(current_api_token.scopes).sort,
              effective_scopes: current_api_token.effective_scopes(Current.hub).sort
            }
          }
        }
      end
    end
  end
end
