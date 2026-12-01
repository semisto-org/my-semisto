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
        user = User.find(params.require(:interface_grant).require(:user_id))

        grant = InterfaceGrant.new(user: user, interface: interface, granted_by: Current.user)
        if InterfaceGrant::GLOBAL_INTERFACES.include?(interface)
          grant.source_hub = Current.hub # planto : tracé réseau, hub null
        else
          grant.hub = Current.hub
        end
        grant.save!

        record_event("interface_grant_granted", grant)
        render json: InterfaceGrantResource.new(grant).serialize, status: :created
      end

      def destroy
        grant = governed_scope.find(params[:id])
        record_event("interface_grant_revoked", grant)
        grant.destroy!
        head :no_content
      end

      private

      def governed_scope
        InterfaceGrant
          .where(hub: Current.hub)
          .or(InterfaceGrant.where(interface: InterfaceGrant::GLOBAL_INTERFACES, source_hub: Current.hub))
      end

      def record_event(action, grant)
        Event.create!(
          action: action,
          actor: Current.user,
          target: grant,
          details: { interface: grant.interface, user_id: grant.user_id, hub_id: grant.hub_id }
        )
      end
    end
  end
end
