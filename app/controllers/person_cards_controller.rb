# La fiche d'une personne — ce que Basecamp ouvre quand on clique un avatar ou
# une @mention : photo, nom, rôle, heure locale, absence, puis les chemins vers
# ce qu'elle fait (activité, tâches, fichiers) et le ping.
#
# Deux rendus, une seule vue : le panneau flottant (`person_card_controller`)
# la demande en fragment (`X-Requested-With`), et le lien nu — sans JavaScript,
# ouvert dans un nouvel onglet — reçoit la même fiche dans le layout.
#
# Isolation : la personne est cherchée parmi les membres du hub COURANT. Un id
# d'un autre hub répond 404, comme partout ailleurs.
class PersonCardsController < ApplicationController
  before_action :require_hub

  def show
    @person = current_hub.users.find(params[:id])
    @membership = current_hub.memberships.find_by(user_id: @person.id)
    @groups = @person.groups.where(hub_id: current_hub.id).order(:name)
    @moi = @person.id == Current.user.id
    @pingable = !@moi && User.pingable_by(Current.user, current_hub).where(id: @person.id).exists?

    if request.xhr?
      render partial: "person_cards/card", locals: card_locals
    else
      render :show, locals: card_locals
    end
  end

  private
    def card_locals
      { person: @person, membership: @membership, groups: @groups, moi: @moi, pingable: @pingable }
    end
end
