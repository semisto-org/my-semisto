module Api
  module V1
    module Conception
      # Parité interface ↔ API — RÉSOUDRE / ROUVRIR un commentaire ancré au plan
      # (ISC-501). Jumeau de `Conception::AnnotationsController#update` : même
      # écriture, même événement (`resolved` / `reopened`), même diffusion. La
      # pose d'un commentaire passe par `POST /recordings` (type Annotation).
      class AnnotationsController < BaseController
        def update
          recording = design_recording!("Annotation", params[:id])
          return unless ensure_project_member!(recording.bucket_id)

          resolved = ActiveModel::Type::Boolean.new.cast(params.require(:resolved)) || false
          recording.recordable.update!(resolved: resolved)
          recording.record_event!(actor: Current.user, action: resolved ? "resolved" : "reopened")
          broadcast!(recording.bucket_id)
          render_recording(recording)
        end
      end
    end
  end
end
