module HubSettings
  # ISC-205 — accueil des Paramètres du hub : tuiles vers chaque réglage
  # (personnes & rôles, pôles, tokens API, Nova skills, conso Nova).
  class DashboardController < BaseController
    def index
      @members_count = current_hub.memberships.count
    end
  end
end
