module Conceptio
  # Phase 7b.1 — la lentille Conceptio (ISC-231/232). Un design N'EST PAS un
  # nouveau modèle : c'est un projet `kind: design`. Conceptio le regarde sous
  # l'angle du pôle design (grant-gated, libellés FR) ; le projet, lui, reste un
  # projet Projecto normal — décision « le design vit DANS son projet », Changelog
  # ISA 2026-07-02 e.
  #
  # Epic #1014 (ISC-849) — la FICHE d'un design a quitté la lentille : elle est
  # la page de l'outil « Conception » du projet (`ConceptsController#show`). Il ne
  # reste ici que l'écran « Projets », vue de coordination cross-designs.
  class DesignsController < BaseController
    # Écran « Projets » — la moitié suivi de la lentille : les designs sortis du
    # triage (pré-design → terminé). Les demandes (Réception / Offre) vivent sur
    # l'écran « Demandes » (Conceptio::RequestsController) — les mélanger ici
    # noyait le suivi des chantiers sous les demandes non traitées.
    def index
      scope = hub_design_projects.design_in_progress
      # ISC-505 — filtre par phase du cycle de vie ; les compteurs se calculent
      # AVANT le filtre, pour que les chips restent navigables.
      @phase_counts = scope.group(:design_phase).count
      # #1061 (ISC-957) — « QU'EST-CE QUI DORT ? » EST UNE QUESTION TRANSVERSALE.
      # Elle ne se pose pas phase par phase : un chantier en veille garde son
      # étape, et c'est justement pour ça qu'on ne le retrouve pas en balayant
      # les phases. Le chip est donc EXCLUSIF de la phase — deux questions, pas
      # une intersection. Et les compteurs par phase continuent de compter les
      # projets en veille dans leur phase : le total reste le total.
      @on_hold_count = scope.design_on_hold.count
      @on_hold = params[:on_hold].present?
      @phase = (Project::DESIGN_PHASES - Project::DESIGN_REQUEST_PHASES).include?(params[:phase]) ? params[:phase] : nil
      @phase = nil if @on_hold
      scope = @on_hold ? scope.design_on_hold : scope
      scope = scope.where(design_phase: @phase) if @phase
      @designs = scope.includes(:pole, :members, project_holders: :contact).order(:name).to_a
      ids = @designs.map(&:id)
      # Les stats de palette d'un coup d'œil : espèces, part rattachée au
      # catalogue (ISC-221 — seule une palette rattachée se chiffre), plants
      # prévus (PlantedQuantities, LA source — jamais une addition parallèle).
      palette_items = design_recordings.active
                                        .where(recordable_type: "PaletteItem", bucket_id: ids)
                                        .preload(:recordable).group_by(&:bucket_id)
      @palette_counts = palette_items.transform_values(&:size)
      @catalogued_counts = palette_items.transform_values { |list| list.count { |r| r.recordable.catalogued? } }
      @plants_totals = PlantedQuantities.totals_for(@designs)
      # Le PRÉVU de la palette — la somme des « Nombre prévu » saisis, l'intention
      # d'avant le plan. Il se lit à côté des plants composés, jamais dedans :
      # `PlantedQuantities` compte ce qui est PLACÉ et garde ce sens intact.
      @planned_totals = palette_items.transform_values { |list| list.sum { |r| r.recordable.quantity.to_i } }
      @hours_by_design = hours_by_project(ids)
      @requests_count = hub_design_projects.design_requests.count
    end

    private

    # ISC-236 AMENDÉ le 2026-09-03 (#1059) — la lentille bornait le porteur du
    # grant aux designs où il était invité, parce que le grant `conceptio` servait
    # AUSSI aux étudiants du cursus. Depuis l'epic #1014, un étudiant entre par
    # l'appartenance à son projet et n'a plus de grant : le grant est devenu le
    # DROIT DE COORDINATION de l'équipe design, et cette liste montre les 37
    # chantiers du hub (`Project.design_coordination_for`). L'écriture, elle, reste
    # l'appartenance au projet — ISC-950.

    # Les heures d'un design viennent des Timesheet du projet — mêmes écritures que
    # le Reporting, pas un agrégat parallèle qui divergerait.
    def hours_by_project(ids)
      return {} if ids.empty?
      design_recordings.active
               .where(recordable_type: "Timesheet", bucket_id: ids)
               .preload(:recordable)
               .each_with_object(Hash.new(0.0)) { |r, acc| acc[r.bucket_id] += r.recordable.hours.to_f }
    end
  end
end
