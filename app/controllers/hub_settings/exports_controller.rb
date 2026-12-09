module HubSettings
  # #813 — « Exporter les données du hub ». Réservé aux admins par
  # `Adminland::BaseController`, et borné au hub courant à chaque requête : un
  # export appartient à SON hub, on ne télécharge pas celui du voisin.
  class ExportsController < BaseController
    def index
      return redirige_vers_react
      @exports = current_hub.hub_exports.recent.includes(:requester).limit(20)
    end

    def create
      # Un seul export en vol à la fois : lancer trois fois de suite produirait
      # trois archives identiques et trois fois le travail, pour rien.
      en_cours = current_hub.hub_exports.where(status: %w[pending running]).exists?
      return redirect_to(hub_settings_exports_path, alert: t("flash.exports.already_running")) if en_cours

      export = current_hub.hub_exports.create!(requester: Current.user)
      HubExportJob.perform_later(export.id)
      redirect_to hub_settings_exports_path, notice: t("flash.exports.started")
    end

    # Téléchargement AUTHENTIFIÉ (admin du hub) et EXPIRABLE : l'URL signée ne
    # vit que quelques minutes, si bien qu'un lien recopié ailleurs cesse vite de
    # servir. La garde d'échéance est côté nous, pas seulement dans la signature.
    def show
      export = current_hub.hub_exports.find(params[:id])
      return redirect_to(hub_settings_exports_path, alert: t("flash.exports.not_ready")) unless export.downloadable?

      redirect_to export.archive.url(expires_in: 5.minutes, disposition: "attachment"), allow_other_host: true
    end
  end
end
