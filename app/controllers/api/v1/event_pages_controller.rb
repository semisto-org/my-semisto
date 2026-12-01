module Api
  module V1
    # Parité interface ↔ API (domaine « reunions ») — G9, la PAGE riche d'un
    # événement : un `Document` enfant du recording de l'événement. Une fois
    # née, elle se lit, s'édite, se commente par `/recordings/{id}` comme tout
    # Document — seule sa NAISSANCE manquait à l'API.
    #
    # Même méthode que l'écran (`ScheduleEntry#create_page!`) : même titre par
    # défaut, même abonnement de l'auteur, même trace. Garde d'unicité
    # idempotente : si la page existe déjà, elle est rendue (200) au lieu d'être
    # doublée ; une création répond 201.
    class EventPagesController < BaseController
      before_action { require_scope!(:projecto) }

      def create
        entry = visible_recordings.where(recordable_type: "ScheduleEntry").find(params[:recording_id]).recordable
        existait = entry.page?
        page = entry.create_page!(by: Current.user, title: params[:title], body: params[:body])
        render json: RecordingResource.new(page).serialize, status: existait ? :ok : :created
      end
    end
  end
end
