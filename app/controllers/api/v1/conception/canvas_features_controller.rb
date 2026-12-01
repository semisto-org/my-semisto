module Api
  module V1
    module Conception
      # Parité interface ↔ API — NOMMER et DÉCRIRE un élément de calque WASPA
      # (F2). Jumeau de `Conception::CanvasFeaturesController#update` : le titre
      # du recording suit le libellé, sinon « Faune » resterait « Faune » dans
      # toute l'app alors que le plan dit « Blaireaux ». La pose et le retrait
      # passent par `POST/DELETE /recordings`.
      class CanvasFeaturesController < BaseController
        def update
          recording = design_recording!("CanvasFeature", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          feature = recording.recordable
          feature.update!(params.permit(:name, :notes).to_h)
          recording.update!(title: feature.display_label)
          broadcast!(recording.bucket_id)
          render_recording(recording)
        end
      end
    end
  end
end
