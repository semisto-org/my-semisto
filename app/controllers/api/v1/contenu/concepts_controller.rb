module Api
  module V1
    module Contenu
      # Le CALAGE d'une scène Conception par jeton (`ConceptsController#update`) :
      # largeur saisie, pas en pourcentage, données de vol, segment tracé
      # (T6 ISC-496). L'aiguillage vit au modèle (`Concept#recalibrate!`).
      #
      # Mêmes portes que l'écran : la scène se résout dans la spine ÉLARGIE à la
      # coordination design (#1059) ; l'écriture se décide par
      # `ConceptionWriteAccess` (la coordination seule lit, n'écrit pas). Pas de
      # rôle Lecteur de session : un jeton n'a pas de session.
      class ConceptsController < BaseController
        # PATCH /concepts/{id}/calibration
        def calibrate
          concept = Recording.readable_with_design_coordination(Current.user, current_hub)
                             .where(recordable_type: "Concept").find(params[:id])
          eteints = Tool.disabled_kinds_for(current_hub)
          raise ActiveRecord::RecordNotFound if eteints.any? && eteints.include?(concept.tool_kind)

          refus = ConceptionWriteAccess.new(user: Current.user, hub: current_hub, design_id: concept.bucket_id)
                                       .write_refusal
          return render_error(refus.to_s, :forbidden) if refus

          segment = params[:calibrate]
          fait = concept.recordable.recalibrate!(
            scene_width_m: params[:scene_width_m], rescale_percent: params[:rescale_percent],
            from_drone: params[:calibrate_from_drone],
            segment: (segment.permit(:ax, :ay, :bx, :by, :distance_m) if segment.respond_to?(:permit))
          )
          return render_error("nothing_to_calibrate", :unprocessable_content) unless fait

          payload = JSON.parse(RecordingResource.new(concept.reload).serialize)
          render json: payload.merge("calibration" => fait.to_s)
        rescue ActiveRecord::RecordInvalid
          render_error("calibration_invalid", :unprocessable_content)
        end
      end
    end
  end
end
