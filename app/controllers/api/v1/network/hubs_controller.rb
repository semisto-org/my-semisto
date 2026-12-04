module Api
  module V1
    module Network
      # ISC-237/238 — CRUD hubs + stats agrégées, réservé aux superadmins (scope
      # `network`). La création passe par le MÊME provisioning transactionnel que
      # l'interface web (`Hub.provision!`) : aucun autre chemin de création n'existe.
      #
      # Supprimer un hub est un geste d'ÉCRAN : un jeton, même superadmin et
      # scopé `network`, ne supprime jamais un hub (`require_screen!`). Créer et
      # modifier restent des gestes d'API (ISC-237/238).
      class HubsController < BaseController
        before_action :require_screen!, only: :destroy

        rescue_from ActiveRecord::RecordInvalid, with: :render_hub_invalid

        # La table du réseau (`/app/network/hubs`) : un hub par ligne, ses
        # agrégats, et l'état de la boucle de fabrication du Builder (ISC-1173) :
        # si le jeton GitHub est posé et sur quel dépôt il pointe, jamais sa valeur.
        def index
          render json: {
            hubs: HubResource.new(Hub.order(:name)).serializable_hash,
            github: { configured: GithubClient.configured?, repo: GithubClient.repo }
          }
        end

        def show
          render json: HubResource.new(Hub.find(params[:id])).serialize
        end

        def create
          if params.dig(:hub, :admin_email).to_s.strip.blank?
            return render_error("invalid", :unprocessable_content,
                                messages: [ I18n.t("network.hubs.admin_email_required") ], fields: [ "admin_email" ])
          end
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

        # Un refus nomme les champs du formulaire en cause : ceux du hub tels
        # quels, et l'e-mail de l'admin initial quand c'est son compte qui refuse.
        def render_hub_invalid(e)
          fields = e.record.errors.attribute_names.map(&:to_s)
          fields = fields.map { |f| f == "email_address" ? "admin_email" : "admin_name" } if e.record.is_a?(User)
          render_error("invalid", :unprocessable_content, messages: e.record.errors.full_messages, fields: fields.uniq)
        end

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
