module Api
  module V1
    # v2 : « Les personnes du projet » (`PersonnesDuProjet`). Le projet se
    # résout comme son accueil (`AccueilDuProjet.trouver`) : l'un de mes hubs,
    # ouvrable par moi, ni gabarit ni Builder ; 404 sinon. Les gestes passent
    # par les portes existantes, avec le hub du projet en X-Hub-Id :
    # POST /projects/{id}/people, POST /projects/{id}/invitations,
    # DELETE /projects/{id}/people/{user_id} et
    # PATCH /my/hub/reglages/projets/{id}/members/{user_id}/role.
    class MyProjectPeopleController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        projet = AccueilDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?

        render json: { project_people: PersonnesDuProjet.new(Current.user, projet).as_json }
      end
    end
  end
end
