module Api
  module V1
    module Conception
      # Parité interface ↔ API — LA PALETTE d'un design.
      #
      #   · `create` — ajouter une espèce ou une variété DU CATALOGUE, avec les
      #     défauts raisonnés du tiroir (`PaletteAddition`, jumeau de
      #     `Conception::NurseryController#create`). Idempotent : une espèce déjà
      #     en palette rend la ligne existante sous 200.
      #   · `update` — les cellules du tableur, le prix, et le rattachement
      #     botanique (`PaletteItem#reviser_fiche!`, jumeau de
      #     `Conception::PaletteItemsController#update`).
      #   · `destroy` — retirer un specimen, REFUSÉ tant qu'il est composé, placé
      #     ou au registre (ISC-570) : le refus NOMME ce qui le retient.
      class PaletteItemsController < BaseController
        def create
          design = hub_design_projects.find(params[:design_id])
          return unless ensure_editor!(design.id)

          variety = params[:variety_id].present? ? ::Plant::Variety.find(params[:variety_id]) : nil
          species = variety&.species || (params[:species_id].present? ? ::Plant::Species.find(params[:species_id]) : nil)
          return render_error("species_or_variety_required", :unprocessable_content) unless variety || species

          result = PaletteAddition.new(design: design, user: Current.user, species: species, variety: variety).call
          broadcast!(design.id) if result.added?
          render_recording(result.recording, status: result.added? ? :created : :ok)
        end

        def update
          recording = design_recording!("PaletteItem", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          recording.recordable.reviser_fiche!(
            params.permit(*PaletteItem::EDITABLE_FIELDS, :unit_price_euros, *PaletteItem::BOTANICAL_KEYS)
          )
          broadcast!(recording.bucket_id)
          render_recording(recording)
        end

        def destroy
          recording = design_recording!("PaletteItem", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          usages = recording.recordable.usages
          return render_error("palette_item_in_use", :unprocessable_content, usages: usages) if usages.any?

          recording.trash!
          recording.record_event!(actor: Current.user, action: "trashed")
          broadcast!(recording.bucket_id)
          head :no_content
        end
      end
    end
  end
end
