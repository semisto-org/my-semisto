module Projects
  # 7b.4-V1.x T9 (ISC-533) — les écritures du suivi : inscrire une plante au
  # registre, noter une intervention, consigner une visite. Trois gestes courts,
  # depuis le même écran.
  #
  # Epic #1014 (ISC-847, Phase 3) — déplacé de
  # `Conceptio::FollowUpEntriesController` sous le projet : garde par
  # appartenance au projet (ISC-844).
  class FollowUpEntriesController < DesignBaseController
    def create
      return unless ensure_editor!(@design.id)

      recordable, title = build_entry(@design)
      Recording.compose!(bucket: @design, creator: Current.user, recordable: recordable, title: title) if recordable

      redirect_to project_follow_up_path(@design), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to project_follow_up_path(@design), alert: t("conceptio.followup.invalid"), status: :see_other
    end

    def update
      return unless ensure_editor!(@design.id)
      recording = @design.recordings.active.where(recordable_type: "PlantRecord").find(params[:id])
      record = recording.recordable

      # La règle (statut connu, santé bornée, notes effaçables) vit au modèle.
      record.suivre!(params.permit(:status, :health_score, :notes))

      respond_to do |format|
        format.json { render json: { status: record.status, health_score: record.health_score } }
        format.html { redirect_to project_follow_up_path(@design), status: :see_other }
      end
    end

    def destroy
      return unless ensure_editor!(@design.id)
      types = %w[PlantRecord Intervention FollowUpVisit]
      @design.recordings.active.where(recordable_type: types).find(params[:id]).trash!
      redirect_to project_follow_up_path(@design), status: :see_other
    end

    private

    # Ce qu'on inscrit au registre : soit un plant PRÉCIS du plan (`marker:12` —
    # celui qui porte un numéro, et par lui son espèce), soit une espèce de la
    # palette sans dire lequel (`item:8`, ou l'ancien `palette_item_id`).
    # Les deux se résolvent DANS le design : un identifiant d'un autre projet ne
    # ramène rien plutôt que d'y rattacher un plant étranger.
    def plant_reference(design)
      kind, id = params[:plant_ref].to_s.split(":", 2)
      id = (kind == "marker" || kind == "item") ? id.to_i : params[:palette_item_id].to_i
      kind = "item" unless kind == "marker"

      if kind == "marker"
        marker = design_recordables(design, "PlantMarker").find { |m| m.id == id }
        [ marker, marker&.palette_item ]
      else
        [ nil, design_recordables(design, "PaletteItem").find { |i| i.id == id } ]
      end
    end

    def design_recordables(design, type)
      design.recordings.active.where(recordable_type: type).preload(:recordable).map(&:recordable)
    end

    def build_entry(design)
      case params[:entry]
      when "plant"
        marker, item = plant_reference(design)
        record = PlantRecord.new(plant_marker: marker, palette_item: item, status: "alive",
                                 health_score: params[:health_score].presence || 100, notes: params[:notes])
        [ record, record.display_name ]
      when "intervention"
        entry = Intervention.new(happened_on: params[:happened_on].presence || Date.current,
                                 kind: params[:kind], notes: params[:notes])
        [ entry, entry.kind_label ]
      when "visit"
        entry = FollowUpVisit.new(happened_on: params[:happened_on].presence || Date.current,
                                  kind: params[:kind], notes: params[:notes])
        [ entry, entry.kind_label ]
      end
    end
  end
end
