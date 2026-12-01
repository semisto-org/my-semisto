module Conception
  # 7b.4-V1 T3 (ISC-497) — les lignes de composition d'un patch. La quantité est
  # la saisie maître (D5) ; l'appartenance au même projet et l'unicité par patch
  # sont gardées sur la spine. Toutes les réponses reviennent au panneau du
  # patch (frame `cn-selection`) : le show du patch EST la réponse canonique.
  class PatchItemsController < BaseController
    def create
      patch = design_recording!("Patch", params.require(:patch_recording_id))
      return unless ensure_editor!(patch.bucket_id)
      palette_item = PaletteItem.find(params.require(:palette_item_id))
      recording = Recording.compose!(
        bucket: patch.bucket, creator: Current.user, parent: patch,
        recordable: PatchItem.new(palette_item:, quantity: palette_item.default_quantity_for(patch.recordable))
      )
      recording.record_event!(actor: Current.user, action: "created")
      broadcast_conception_change!(patch.bucket_id)
      redirect_to conception_patch_path(patch), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to conception_patch_path(patch), status: :see_other
    end

    def update
      recording = design_recording!("PatchItem", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      recording.recordable.update!(quantity: params.require(:patch_item)[:quantity].to_i)
      broadcast_conception_change!(recording.bucket_id)
      redirect_to conception_patch_path(recording.parent), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to conception_patch_path(recording.parent), status: :see_other
    end

    # Retrait d'une ligne = corbeille spine (récupérable, tracé dans l'activité),
    # confirmé côté client — toute suppression exige une confirmation.
    def destroy
      recording = design_recording!("PatchItem", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      patch = recording.parent
      recording.trash!
      recording.record_event!(actor: Current.user, action: "trashed")
      broadcast_conception_change!(recording.bucket_id)
      redirect_to conception_patch_path(patch), status: :see_other
    end
  end
end
