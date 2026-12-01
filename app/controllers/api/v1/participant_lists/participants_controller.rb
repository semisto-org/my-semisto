module Api
  module V1
    module ParticipantLists
      # Parité — INSCRIRE quelqu'un à la main dans une formation, jumeau de
      # `ParticipantsController#create`. `POST /recordings` composait un
      # participant à partir d'un `contact_id` existant ; l'écran, lui, retrouve
      # la personne du hub par e-mail (casse ignorée) ou la crée, pose son nom, et
      # trace « registered ». C'est ce geste-là, `Participant.register_manually!`.
      #
      # Le doublon d'inscription (#704) sort sous son code de spine
      # (`participant_already_registered`), via `render_invalid`.
      class ParticipantsController < TrainingToolController
        def create
          list = find_list!(params[:participant_list_id])
          category = if params[:participant_category_id].present?
            openable_recordings.where(recordable_type: "ParticipantCategory").find(params[:participant_category_id]).recordable
          end
          recording = Participant.register_manually!(
            list: list, creator: Current.user,
            first_name: params[:first_name], last_name: params[:last_name], email: params[:email],
            category: category, status: params[:status]
          )
          render json: { participant: serialize_participant(recording) }, status: :created
        end
      end
    end
  end
end
