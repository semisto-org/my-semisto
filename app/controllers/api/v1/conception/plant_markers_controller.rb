module Api
  module V1
    module Conception
      # Parité interface ↔ API — AJUSTER UN PLANT (position, numéro, houppier).
      # Jumeau de `Conception::PlantMarkersController#update` : le houppier se
      # saisit en MÈTRES, la conversion en centimètres et la garde des 50 m
      # vivent au modèle (`diameter_m=`). Un numéro vide retire le numéro. Le
      # retrait d'un plant passe par `DELETE /recordings/{id}`.
      class PlantMarkersController < BaseController
        def update
          recording = design_recording!("PlantMarker", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          attrs = params.permit(:x, :y, :number, :diameter_m).to_h
          attrs["number"] = nil if attrs["number"] == ""
          recording.recordable.update!(attrs)
          broadcast!(recording.bucket_id)
          render_recording(recording)
        end
      end
    end
  end
end
