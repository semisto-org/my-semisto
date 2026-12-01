module Projects
  # 7b.4-V1 T4b (ISC-492) — les exports tableur : palette (colonnes de la vue
  # courante, filtres appliqués) et liste de plantation par patch, en `.xlsx`
  # et `.csv`. Les nombres partent en nombres — jamais localisés.
  #
  # Epic #1014 (ISC-847, Phase 3) — déplacé de
  # `Conceptio::PaletteExportsController` sous le projet : garde par appartenance
  # au projet (ISC-844). Les deux liens qui les déclenchent vivent dans
  # l'éditeur, devenu lui aussi un écran du projet en Phase 4 (ISC-848) — d'où la
  # liste des vues lue chez lui, `Projects::ConceptionEditorsController`, qui est
  # désormais son voisin de palier.
  class PaletteExportsController < DesignBaseController
    XLSX_TYPE = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet".freeze

    def palette
      view = Projects::ConceptionEditorsController::PALETTE_VIEWS.include?(params[:view]) ? params[:view] : "selection"
      rows = filtered_items(@design)
      availability = view == "supply" ? NurseryAvailability.for(rows.map(&:recordable), hub: current_hub) : nil
      exporter = PaletteExporter.new(view: view, rows: rows, assigned: assigned_for(@design), availability: availability)
      deliver(exporter)
    end

    def planting
      concept = @design.tools.find_by(kind: "plan")&.root_recording
      raise ActiveRecord::RecordNotFound unless concept&.recordable_type == "Concept"
      children = concept.children.active.preload(:recordable).to_a
      patches = children.select { |r| r.recordable_type == "Patch" }
      items_by_patch = Recording.active.where(parent_id: patches.map(&:id), recordable_type: "PatchItem")
                                .preload(recordable: :palette_item).group_by(&:parent_id)
      # F1 — les sujets isolés partent au chantier eux aussi.
      isolated = Recording.where(id: children.select { |r| r.recordable_type == "PlantMarker" }.map(&:id))
                          .preload(recordable: :palette_item).to_a
      # ISC-567 — les plants PLACÉS, pour que la liste porte leurs numéros comme
      # le plan imprimé : les deux documents partent ensemble au chantier.
      markers_by_patch = Recording.active.where(parent_id: patches.map(&:id), recordable_type: "PlantMarker")
                                  .preload(:recordable).group_by(&:parent_id)
      deliver(PlantingExporter.new(concept: concept.recordable, patches: patches,
                                   items_by_patch: items_by_patch, isolated_markers: isolated,
                                   markers_by_patch: markers_by_patch))
    end

    private

    def deliver(exporter)
      respond_to do |format|
        format.csv { send_data exporter.to_csv, filename: "#{exporter.filename}.csv", type: "text/csv" }
        format.xlsx { send_data exporter.to_xlsx, filename: "#{exporter.filename}.xlsx", type: XLSX_TYPE }
      end
    end

    def filtered_items(design)
      items = design.recordings.active.where(recordable_type: "PaletteItem")
                    .preload(recordable: { variety: :species }).to_a
      if (q = params[:q].to_s.strip).present?
        needle = q.downcase
        items = items.select { |r| "#{r.recordable.display_name} #{r.recordable.name}".downcase.include?(needle) }
      end
      strata = Array(params[:strata]) & PaletteItem::STRATA
      items = items.select { |r| strata.include?(r.recordable.strata) } if strata.any?
      items.sort_by { |r| [ PaletteItem::STRATA.index(r.recordable.strata) || 99, r.recordable.display_name.downcase ] }
    end

    # Les agrégats « Surface assignée / Quantité » — mêmes règles que l'onglet,
    # parce que c'est LE MÊME OBJET qui les calcule (F1, `PlantedQuantities`) :
    # deux additions écrites deux fois finissent toujours par diverger.
    def assigned_for(design) = PlantedQuantities.for(design)
  end
end
