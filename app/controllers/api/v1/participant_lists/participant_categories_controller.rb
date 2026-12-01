module Api
  module V1
    module ParticipantLists
      # Parité — poser un TARIF sous une formation, jumeau de
      # `ParticipantCategoriesController#create`. `POST /recordings` savait déjà
      # composer une ParticipantCategory, mais ni en euros ni avec son ACOMPTE :
      # c'est l'acompte qui décide de ce que le formulaire public débite. Ici, le
      # même `ParticipantCategory.add_to!` que l'écran.
      class ParticipantCategoriesController < TrainingToolController
        def create
          list = find_list!(params[:participant_list_id])
          recording = ParticipantCategory.add_to!(list, creator: Current.user,
                                                         attributes: params.permit(*ParticipantCategory::TARIFF_FIELDS))
          render json: { participant_category: Api::V1::ParticipantCategoriesController.serialize(recording) },
                 status: :created
        end
      end
    end
  end
end
