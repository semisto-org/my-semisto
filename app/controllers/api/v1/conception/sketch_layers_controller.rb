module Api
  module V1
    module Conception
      # Parité interface ↔ API — RENOMMER un calque de croquis (ISC-605). Jumeau
      # de `Conception::SketchLayersController#update` : le titre du recording
      # suit le nom. Les traits se remplacent par `PATCH /recordings/{id}`
      # (`strokes`), la création et la corbeille par la spine.
      class SketchLayersController < BaseController
        def update
          recording = design_recording!("SketchLayer", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          layer = recording.recordable
          layer.update!(name: params.require(:name))
          recording.update!(title: layer.display_label)
          broadcast!(recording.bucket_id)
          render_recording(recording)
        end
      end
    end
  end
end
