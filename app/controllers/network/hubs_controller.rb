module Network
  # ISC-237/238 : la surface superadmin de gestion des hubs vit dans l'app React
  # (`/app/network/hubs`, API `Api::V1::Network::HubsController`), y compris la
  # création, qui passe par `POST /api/v1/hubs` et le MÊME `Hub.provision!`.
  # Restent ici les anciennes adresses, redirigées. La garde superadmin
  # d'InterfaceController (interface_key « network ») passe AVANT : un
  # non-superadmin est toujours renvoyé à la racine, seul un superadmin est
  # redirigé.
  class HubsController < InterfaceController
    self.interface_key = "network"

    def index
      redirect_to "/app/network/hubs"
    end

    def show
      redirect_to "/app/network/hubs/#{params[:id].to_i}"
    end

    def new
      redirect_to "/app/network/hubs/new"
    end
  end
end
