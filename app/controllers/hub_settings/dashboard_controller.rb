module HubSettings
  # ISC-205 — accueil des Paramètres du hub : tuiles vers chaque réglage
  # (personnes & rôles, pôles, tokens API, Nova skills, conso Nova).
  class DashboardController < BaseController
    # Les tuiles sont en React (`/app/hub/settings`, après la garde admin du hub). `?ancienne=1` garde la page v1 :
    # c'est celle que mesurent les sondes de lentille (cadre, barre, avatar, en-tête).
    def index
      return if params[:ancienne].blank? && redirige_vers_react

      @members_count = current_hub.memberships.count
    end
  end
end
