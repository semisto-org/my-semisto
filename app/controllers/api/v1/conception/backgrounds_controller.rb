module Api
  module V1
    module Conception
      # Parité interface ↔ API — LES FONDS DE PLAN d'une scène (#1325) : poser,
      # tourner, remettre à zéro, définir par défaut, réordonner, renommer,
      # supprimer. Jumeau de `Conception::BackgroundsController` (hors dépôt
      # d'image, qui est un envoi de fichier). Chaque écriture est une décision de
      # conception : `ensure_editor!` sur chaque geste.
      #
      # Un geste par requête, comme à l'écran — dans cet ordre de priorité :
      # `pose` > `rotation` > `reset_pose` > `make_default` > `move` > `name`.
      class BackgroundsController < BaseController
        before_action :set_background

        def update
          design = @background.concept.bucket
          return unless ensure_editor!(design.id)

          apply!(@background)
          broadcast!(design.id)
          render json: background_json(@background.reload)
        rescue ActiveRecord::RecordInvalid
          render_error("invalid", :unprocessable_content, messages: @background.errors.full_messages)
        end

        # Le défaut parti, le suivant prend la place ; le dernier parti, la scène
        # redevient « sans fond » (`Concept#reassign_default_background!`).
        def destroy
          concept = @background.concept
          design = concept.bucket
          return unless ensure_editor!(design.id)

          @background.destroy!
          concept.reload.reassign_default_background!
          broadcast!(design.id)
          head :no_content
        end

        private

        def apply!(background)
          if (pose = params[:pose]).present?
            background.update_pose!(scale: pose[:scale], dx: pose[:dx], dy: pose[:dy], rotation: pose[:rotation])
          elsif params[:rotation].present?
            background.rotate!(degrees: params[:rotation])
          elsif ActiveModel::Type::Boolean.new.cast(params[:reset_pose])
            background.reset_pose!
          elsif ActiveModel::Type::Boolean.new.cast(params[:make_default])
            background.concept.update!(default_background: background)
          elsif params[:move].present?
            background.move!(params[:move])
          else
            background.rename!(params.require(:name))
          end
        end

        # Le fond est cherché DANS les scènes que l'on coordonne — jamais par
        # `ConceptBackground.find`, qui ouvrirait les fonds de tous les hubs à qui
        # devine un identifiant.
        def set_background
          return if performed?

          concepts = design_recordings.active.where(recordable_type: "Concept").select(:recordable_id)
          @background = ConceptBackground.where(concept_id: concepts).find(params[:id])
        end

        def background_json(background)
          { background: { id: background.id, name: background.display_name, position: background.position,
                          default: background.concept.default_background_id == background.id,
                          pose: background.pose_state, rotation: background.rotation.to_f } }
        end
      end
    end
  end
end
