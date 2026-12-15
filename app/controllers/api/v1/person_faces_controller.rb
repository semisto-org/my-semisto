module Api
  module V1
    # v2: the faces of the current hub. Most screens only know a person by name
    # (an event's organizers, a comment's author), so the app reads this list
    # once and every avatar drawn from a name finds its photo here (v1 drew
    # `shared/_avatar` from the user record everywhere).
    #
    # Only the members of the CURRENT hub (X-Hub-Id) who uploaded an avatar,
    # nothing the person card does not already show: id, name, display_name,
    # avatar_url.
    class PersonFacesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        faces = Current.hub.users.joins(:avatar_attachment).with_attached_avatar.order(:id).distinct.map do |user|
          { id: user.id, name: user.full_name, display_name: user.display_name, avatar_url: PersonCard.avatar_path(user) }
        end
        render json: { faces: faces }
      end
    end
  end
end
