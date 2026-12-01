module Api
  module V1
    module Network
      # ISC-237/238 — CRUD hubs + stats agrégées, réservé aux superadmins (scope
      # `network`). La création passe par le MÊME provisioning transactionnel que
      # l'interface web (`Hub.provision!`) : aucun autre chemin de création n'existe.
      class HubsController < BaseController
        def index
          render json: HubResource.new(Hub.order(:name)).serialize
        end

        def show
          render json: HubResource.new(Hub.find(params[:id])).serialize
        end

        def create
          hub, admin, invited = Hub.provision!(**provision_params)
          PasswordsMailer.reset(admin, from_admin: true).deliver_later if invited
          render json: HubResource.new(hub).serialize, status: :created
        end

        def update
          hub = Hub.find(params[:id])
          hub.update!(update_params)
          render json: HubResource.new(hub).serialize
        end

        def destroy
          Hub.find(params[:id]).destroy!
          head :no_content
        end

        private

        def provision_params
          p = params.require(:hub).permit(:name, :slug, :default_locale, :country, :currency, :admin_email, :admin_name)
          {
            name: p[:name], slug: p[:slug], locale: p[:default_locale],
            country: p[:country], currency: p[:currency],
            admin_email: p[:admin_email], admin_name: p[:admin_name]
          }
        end

        # Mise à jour bornée : identité/config du hub, jamais de contenu.
        def update_params
          params.require(:hub).permit(:name, :default_locale, :country, :currency)
        end
      end
    end
  end
end
