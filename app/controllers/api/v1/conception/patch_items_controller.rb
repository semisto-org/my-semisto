module Api
  module V1
    module Conception
      # Parité interface ↔ API — la QUANTITÉ d'une ligne de composition, saisie
      # maître (D5). Jumeau de `Conception::PatchItemsController#update`. Le
      # retrait d'une ligne passe par `DELETE /recordings/{id}`.
      class PatchItemsController < BaseController
        def update
          recording = design_recording!("PatchItem", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          recording.recordable.update!(quantity: params.require(:quantity).to_i)
          broadcast!(recording.bucket_id)
          render_recording(recording)
        end
      end
    end
  end
end
