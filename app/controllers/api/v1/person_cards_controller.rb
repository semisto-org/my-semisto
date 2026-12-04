module Api
  module V1
    # v2: the person card (v1 `person_cards#show`), what opens on a name or an
    # avatar: avatar, name, hub role, groups, local time, absence, then the paths
    # to what the person does and the ping.
    #
    # Isolation as in v1: the person is looked up among the members of the
    # CURRENT hub (X-Hub-Id); an id from another hub answers 404. Nothing is
    # shown that the v1 card does not show.
    class PersonCardsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        person = Current.hub.users.find(params[:id])
        render json: { person_card: PersonCard.new(person, viewer: Current.user, hub: Current.hub).as_json }
      end
    end
  end
end
