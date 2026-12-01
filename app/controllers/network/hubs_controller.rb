module Network
  # ISC-237/238 — surface superadmin de gestion des hubs. Hérite d'InterfaceController
  # (interface_key « network ») → garde superadmin déjà en place (redirige les non-
  # superadmins). SEUL point de création de hub du système (north-star B). N'expose
  # QUE des agrégats (ISC-241) : aucune donnée de contenu d'un hub ici.
  class HubsController < InterfaceController
    self.interface_key = "network"

    def index
      @hubs = Hub.order(:name)
    end

    def show
      @hub = Hub.find(params[:id])
      @stats = @hub.stats
    end

    def new
      @hub = Hub.new(currency: "EUR", default_locale: "fr")
    end

    def create
      hub, admin, invited = Hub.provision!(**provision_params)
      PasswordsMailer.reset(admin, from_admin: true).deliver_later if invited
      redirect_to network_hub_path(hub), notice: t("network.hubs.created", name: hub.name)
    rescue ActiveRecord::RecordInvalid => e
      @hub = Hub.new(hub_params)
      flash.now[:alert] = e.record.errors.full_messages.to_sentence
      render :new, status: :unprocessable_content
    end

    private

    def provision_params
      p = params.require(:hub).permit(:name, :slug, :default_locale, :country, :currency, :admin_email, :admin_name)
      {
        name: p[:name],
        slug: p[:slug],
        locale: p[:default_locale],
        country: p[:country],
        currency: p[:currency],
        admin_email: p[:admin_email],
        admin_name: p[:admin_name]
      }
    end

    # Pour re-remplir le formulaire après une erreur (sans les champs admin_*).
    def hub_params
      params.require(:hub).permit(:name, :slug, :default_locale, :country, :currency)
    end
  end
end
