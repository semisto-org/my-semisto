module Projects
  # 7b.4-V1.x T9 (ISC-533/534, PRD §6.10) — le suivi de vie du jardin, après la
  # plantation. Trois registres qui répondent à trois questions : qu'est-ce qui
  # pousse vraiment, qu'est-ce qu'on y a fait, qu'est-ce qu'on a vu en revenant.
  #
  # Epic #1014 (ISC-847, Phase 3) — déplacé de `Conceptio::FollowUpsController`
  # sous le projet : shell Projecto, garde par appartenance au projet (ISC-844).
  class FollowUpsController < DesignBaseController
    def show
      # ISC-925 (#1050) — le fil remonte à la page de l'outil « Conception ».
      @concept = conception_recording(@design)
      @records = recordings_of("PlantRecord").sort_by { |r| r.recordable.sort_key }
      @interventions = recordings_of("Intervention").sort_by { |r| r.recordable.happened_on }.reverse
      @visits = recordings_of("FollowUpVisit").sort_by { |r| r.recordable.happened_on }.reverse
      # F1 — « au plan » = composition + sujets isolés (PlantedQuantities).
      @plan_total = PlantedQuantities.for(@design).total
      @candidates = @design.recordings.active.where(recordable_type: "PaletteItem")
                           .preload(:recordable).map(&:recordable).sort_by { |i| i.display_name.to_s }
      @marker_candidates = unrecorded_markers
    end

    # ISC-534 — la date de plantation réelle : l'année 0 de la vue temporelle.
    def update
      return unless ensure_editor!(@design.id)
      @design.update!(design_planted_on: params[:design_planted_on].presence)
      redirect_to project_follow_up_path(@design), status: :see_other
    end

    private

    def recordings_of(type)
      @design.recordings.active.where(recordable_type: type).preload(:recordable).to_a
    end

    # Les plants NUMÉROTÉS du plan qui ne sont pas encore au registre : ce sont
    # eux qu'on inscrit en revenant du terrain. Un marqueur sans numéro n'aide
    # personne à retrouver l'arbre, il reste hors de la liste — l'espèce seule
    # suffit alors.
    def unrecorded_markers
      taken = @records.filter_map { |r| r.recordable.plant_marker_id }.to_set
      @design.recordings.active.where(recordable_type: "PlantMarker")
             .preload(recordable: :palette_item).map(&:recordable)
             .select { |m| m.number.present? && !taken.include?(m.id) }
             .sort_by { |m| [ m.display_species.to_s, m.number ] }
    end
  end
end
