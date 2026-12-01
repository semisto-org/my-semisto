module Api
  module V1
    module Conception
      # Parité interface ↔ API — ÉDITER UN PATCH (nom, état, couleur, sommets),
      # COMPOSER une ligne, et PLACER / RETIRER les plants d'une ligne. Jumeau de
      # `Conception::PatchesController#update`, `PatchItemsController#create` et
      # `PlantMarkersController#create` / `#destroy_all` : les invariants
      # (polygone valide, item du même projet, unicité de la ligne) vivent sur
      # les modèles et la spine, ce contrôleur ne fait que traduire. Le tracé et
      # la corbeille d'un patch passent par `POST/DELETE /recordings`.
      class PatchesController < BaseController
        def update
          recording = design_recording!("Patch", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          patch = recording.recordable
          attrs = params.permit(:name, :state, :color).to_h.compact_blank
          attrs[:vertices] = vertices_param if params[:vertices].present?
          patch.update!(attrs)
          recording.update!(title: patch.name) if attrs["name"].present?
          broadcast!(recording.bucket_id)
          render_recording(recording)
        end

        # La ligne de composition naît avec la quantité RAISONNÉE de l'écran
        # (densité × surface, `PaletteItem#default_quantity_for`) — pas un zéro.
        def add_item
          patch = design_recording!("Patch", params[:id])
          return unless ensure_editor!(patch.bucket_id)

          palette_item = palette_item_of!(patch.bucket, params.require(:palette_item_id))
          recording = Recording.compose!(
            bucket: patch.bucket, creator: Current.user, parent: patch,
            recordable: PatchItem.new(palette_item: palette_item,
                                      quantity: palette_item.default_quantity_for(patch.recordable))
          )
          recording.record_event!(actor: Current.user, action: "created")
          broadcast!(patch.bucket_id)
          render_recording(recording, status: :created)
        end

        # T6 — « placer les {n} » : les plants qui manquent à la ligne de cet item.
        def place_markers
          patch = design_recording!("Patch", params[:id])
          return unless ensure_editor!(patch.bucket_id)

          palette_item = palette_item_of!(patch.bucket, params.require(:palette_item_id))
          placed = patch.recordable.place_missing_markers!(palette_item: palette_item, creator: Current.user)
          broadcast!(patch.bucket_id)
          render json: { placed: placed, patch_id: patch.id }, status: :created
        end

        # Retrait EN BLOC des placements d'une ligne (corbeille spine).
        def clear_markers
          patch = design_recording!("Patch", params[:id])
          return unless ensure_editor!(patch.bucket_id)

          removed = patch.recordable.trash_line_markers!(params.require(:palette_item_id))
          broadcast!(patch.bucket_id)
          render json: { removed: removed, patch_id: patch.id }
        end

        private

        # Pas de strong params sur `vertices` : un tableau de tableaux ne passe pas
        # `permit`. La forme se coerce ici, la validation vit au modèle.
        def vertices_param
          raw = params[:vertices]
          raw = JSON.parse(raw) if raw.is_a?(String)
          Array(raw).map { |p| [ p[0].to_f, p[1].to_f ] }
        end

        # L'item est cherché DANS la palette de ce design : un identifiant d'un
        # autre projet (ou d'un autre hub) est un 404, jamais un rattachement.
        def palette_item_of!(design, id)
          design.recordings.active.where(recordable_type: "PaletteItem", recordable_id: id).first!.recordable
        end
      end
    end
  end
end
