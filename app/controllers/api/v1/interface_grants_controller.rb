module Api
  module V1
    # ISC-202 — CRUD des InterfaceGrant réservé aux admins du hub. Un admin
    # attribue/révoque l'accès aux interfaces de la constellation (y compris à
    # lui-même) ; chaque opération produit un Event de traçabilité.
    class InterfaceGrantsController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :require_api_admin!

      # Grants gouvernés depuis ce hub : les grants hub-scopés du hub + les grants
      # planto attribués depuis ce hub (source_hub).
      def index
        grants = InterfaceGrant
          .where(hub: Current.hub)
          .or(InterfaceGrant.where(interface: InterfaceGrant::GLOBAL_INTERFACES, source_hub: Current.hub))
          .order(:interface, :id)
        render json: InterfaceGrantResource.new(grants).serialize
      end

      def create
        interface = params.require(:interface_grant).require(:interface).to_s
        # 2026-12 (C5) : la personne est cherchée PARMI LES MEMBRES du hub, comme
        # à l'écran (`current_hub.memberships.find`). Un admin d'ici n'attribue
        # plus de lentille à un compte d'un autre hub : 404, rien n'est écrit.
        user = User.where(id: Current.hub.memberships.select(:user_id))
                   .find(params.require(:interface_grant).require(:user_id))

        grant = InterfaceGrant.accorder_depuis_hub(hub: Current.hub, user: user, interface: interface, par: Current.user)
        raise ActiveRecord::RecordInvalid, grant unless grant.persisted?

        render json: InterfaceGrantResource.new(grant).serialize, status: :created
      rescue InterfaceGrant::LentilleInconnue
        # Comme l'écran : seules les lentilles gérables d'ici. Les grants gelés
        # existants restent révocables (`destroy`, `governed_scope`).
        render_error("unknown_lens", :unprocessable_content, allowed: InterfaceGrant::GERABLES_DEPUIS_LE_HUB)
      end

      def destroy
        governed_scope.find(params[:id]).retirer_depuis_hub!(par: Current.user)
        head :no_content
      end

      private

      def governed_scope
        InterfaceGrant
          .where(hub: Current.hub)
          .or(InterfaceGrant.where(interface: InterfaceGrant::GLOBAL_INTERFACES, source_hub: Current.hub))
      end
    end
  end
end
