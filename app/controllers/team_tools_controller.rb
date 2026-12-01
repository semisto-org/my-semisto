# « OUTILS D'ÉQUIPE » (Michael, 2026-10-28) : la page qui range les outils dont
# toute l'équipe se sert, sans droit d'app à porter. La barre latérale pointe
# vers elle ; chaque outil en est une sous-page (`/team-tools/…`). Le premier :
# les Sondages. Même porte que les sondages : un membre du hub courant.
class TeamToolsController < ApplicationController
  before_action :require_hub
  before_action :require_hub_member

  def index
    @open_polls = current_hub.polls.open_now.count
  end

  private

  def require_hub_member
    head :not_found unless current_membership
  end
end
