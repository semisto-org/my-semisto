module Api
  module V1
    module ParticipantLists
      # Parité — RENOMMER un document de formation, jumeau de
      # `TrainingDocumentsController#update`. `PATCH /recordings/{id}` ne changeait
      # que le titre du recording : le portail My Semisto, qui lit le NOM du
      # document, continuait d'afficher l'ancien. `TrainingDocument#rename!` fait
      # bouger les deux ensemble.
      #
      # Ce qui n'est PAS ici : le dépôt (fichiers en multipart, hors périmètre de
      # l'API JSON) et le retrait (`DELETE /recordings/{id}`, la corbeille de la
      # spine — exactement le geste de l'écran).
      class DocumentsController < TrainingToolController
        def update
          list = find_list!(params[:participant_list_id], academy_only: true)
          recording = Recording.active.find_by!(id: params[:id], recordable_type: "TrainingDocument",
                                                bucket_id: list.bucket_id)
          return render_error("name_required", :unprocessable_content) unless recording.recordable.rename!(params[:name])

          document = recording.recordable
          render json: {
            training_document: {
              recording_id: recording.id, id: document.id, name: document.name,
              schedule_entry_id: document.schedule_entry_id, uploaded_by: document.uploaded_by,
              uploaded_at: document.uploaded_at
            }
          }
        end
      end
    end
  end
end
