module Api
  module V1
    module Projects
      # Parité interface ↔ API — L'ALBUM DE CHANTIER d'une scène (Immich).
      #
      # Jumeau de `Projects::WorksitePhotosController#update`. Un geste par
      # requête, dans le même ordre que l'écran, chacun une méthode de la scène
      # (`Concept`) :
      #   · `album_id`        → relier l'album (lu chez Immich d'abord) ;
      #   · `detach`          → délier l'album (positions et détections gardées) ;
      #   · `place_asset_id`  → poser À LA MAIN une photo sans coordonnées (x, y) ;
      #   · `unplace_asset_id`→ retirer cette position ;
      #   · `dx_m` / `dy_m`   → décaler le calque de photos, en mètres ;
      #   · rien de tout ça   → horodater une resynchronisation.
      # Rien ne part vers Immich : tout s'écrit sur la scène.
      class WorksitePhotosController < DesignBaseController
        def update
          return unless ensure_editor!

          scene = scene_recording.recordable
          if params[:album_id].present?
            album = ImmichClient.new.album(params[:album_id])
            return render_error("album_not_found", :unprocessable_content) unless album

            scene.link_album!(id: album[:id], name: album[:name])
          elsif ActiveModel::Type::Boolean.new.cast(params[:detach])
            scene.unlink_album!
          elsif params[:place_asset_id].present?
            scene.place_media!(asset_id: params[:place_asset_id], x: params[:x], y: params[:y])
          elsif params[:unplace_asset_id].present?
            scene.unplace_media!(asset_id: params[:unplace_asset_id])
          elsif params[:dx_m].present?
            scene.shift_album!(dx_m: params[:dx_m], dy_m: params[:dy_m])
          else
            scene.touch_album_sync!
          end

          render json: RecordingResource.new(scene_recording.reload).serialize
        rescue ImmichClient::Error => e
          render_error("immich_unavailable", :bad_gateway, reason: e.message)
        end

        private

        def scene_recording
          @scene_recording ||= begin
            root = @design.tools.find_by(kind: "plan")&.root_recording
            raise ActiveRecord::RecordNotFound unless root&.recordable_type == "Concept"

            root
          end
        end
      end
    end
  end
end
