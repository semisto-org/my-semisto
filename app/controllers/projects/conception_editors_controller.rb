module Projects
  # 7b.4-V1 T2/T3/T4 (ISC-488/489/493/494) — l'éditeur « Conception » plein
  # écran d'un projet design : la scène Concept (fond + calques WASPA + patches
  # + marqueurs), le rail palette, l'onglet Patches (dashboard + alertes) et
  # l'onglet Palette (le « tableur vivant » 5 vues). L'éditeur ne crée AUCUNE
  # vérité propre : tout est recordable du projet.
  #
  # Epic #1014 (ISC-848, Phase 4) — IL EST DEVENU UN ÉCRAN DU PROJET. Il vivait
  # sous `/conceptio/designs/:design_id/conception`, dans le shell de la lentille
  # et derrière son grant ; #1052 avait dû neutraliser ce grant au cas par cas
  # (`Conceptio::ProjectGoverned`) parce qu'il refoulait un membre du projet au
  # seuil de son propre plan. Il hérite maintenant de `DesignBaseController`
  # comme l'analyse (Phase 2), les devis et le suivi (Phase 3) : la garde est
  # l'appartenance au projet par CONSTRUCTION, il n'y a plus de module à poser.
  #
  # Ce qui ne change pas : le layout `editor` (plein écran par nature — c'est le
  # seul écran de l'outil qui ne rend pas dans le shell Projecto), le rôle de
  # session Lecteur/Éditeur (ISC-503) et la diffusion temps réel
  # (`conception_<id>`). Ce qui change : on l'ouvre depuis la page de l'outil, et
  # son geste de sortie y revient (`concept_path`), au lieu de retomber dans une
  # lentille où l'on n'était pas entré.
  class ConceptionEditorsController < DesignBaseController
    layout "editor"

    TABS = %w[concept patches palette temporal].freeze
    PALETTE_VIEWS = %w[selection supply quantities worksite maintenance].freeze

    def show
      # `@design` est déjà résolu par `DesignBaseController#set_design`
      # (`params[:project_id]`) : la garde de projet est le `before_action`.
      @tab = TABS.include?(params[:tab]) ? params[:tab] : "concept"
      @concept = concept_recording_for(@design)
      # #1192 (ISC-1214) — CE QUE CETTE PERSONNE VEUT VOIR, AVANT DE PEINDRE.
      # La page se peignait aux valeurs du hub puis un `apply()` la corrigeait au
      # montage : un clignotement visible sur une scène lourde. Les préférences
      # arrivent donc AVANT le rendu, et les helpers (`geo_layers`,
      # `waspa_layer_style`, `sketch_eye_class`) s'en servent pour servir un HTML
      # déjà juste.
      @layer_prefs = ConceptioLayerPreferences.for(Current.user, @design.id)
      # #1325 (ISC-1373/1374) — LA LISTE DES FONDS, ET CELUI QUE CETTE PERSONNE
      # REGARDE. Le choix est personnel et servi RENDU, comme les calques : la
      # page ne se peint pas au fond par défaut pour se corriger au montage.
      # `background_for` porte la garde d'appartenance — une préférence qui
      # pointerait le fond d'une autre scène retombe sur le défaut.
      @backgrounds = @concept.recordable.backgrounds.to_a
      @background = @concept.recordable.background_for(Current.user)
      children = @concept.children.active.preload(:recordable)
      @patches  = children.select { |r| r.recordable_type == "Patch" }
      @features = children.select { |r| r.recordable_type == "CanvasFeature" }
      # F1 — les marqueurs enfants de la SCÈNE sont les sujets isolés : un plant
      # posé hors patch (le noyer au milieu du pré). Ceux qui portent un
      # specimen comptent dans l'addition ; les autres (legacy/D15) sont
      # dessinés sans être comptés — voir `PlantedQuantities`.
      @markers  = children.select { |r| r.recordable_type == "PlantMarker" }
      # #1275 — le cercle du plan porte la couleur de la STRATE, qui vit sur
      # l'item de palette : sans ce préchargement, un plan de 400 plants fait
      # 400 requêtes de plus. `preload(:recordable)` ne peut pas descendre plus
      # bas — `recordable` est polymorphe et les autres types n'ont pas
      # `palette_item` ; on précharge donc les recordables déjà en main.
      ActiveRecord::Associations::Preloader.new(
        records: @markers.map(&:recordable), associations: :palette_item
      ).call if @markers.any?
      # ISC-602 — les calques de croquis, dans l'ordre de création : le plus
      # récent se dessine au-dessus (empilement), le panneau les liste inversés.
      @sketch_layers = children.select { |r| r.recordable_type == "SketchLayer" }.sort_by(&:created_at)
      # T7a (ISC-501) — les épingles du plan : annotations OUVERTES seulement
      # (résolu = retiré du plan) ; le compteur du bouton porte les ouvertes.
      annotations = children.select { |r| r.recordable_type == "Annotation" }
      @open_annotations = annotations.reject { |r| r.recordable.resolved? }

      # Compositions et moteur d'alertes — préchargés une fois pour les
      # étiquettes du canvas (pastille, quantité) comme pour le dashboard.
      @items_by_patch = Recording.active.where(parent_id: @patches.map(&:id), recordable_type: "PatchItem")
                                 .preload(recordable: :palette_item).group_by(&:parent_id)
      # T6 (ISC-499) — les marqueurs PLACÉS vivent en enfants spine de leur
      # patch ; ceux de la scène (D15/legacy) restent rendus tels quels.
      @markers_by_patch = Recording.active.where(parent_id: @patches.map(&:id), recordable_type: "PlantMarker")
                                   .preload(recordable: :palette_item).group_by(&:parent_id)
      # T8a (ISC-506) — la dispo pépinière des items COMPOSÉS nourrit la règle Appro.
      # F1 — l'addition unique de la scène : composition + sujets isolés. Tout
      # ce qui compte des plants (KPI, vue Quantités, exports, devis) la lit.
      # #1320 — et les marqueurs ENFANTS DE PATCH avec : le rail dit « posé »,
      # c'est-à-dire le nombre de ronds sur le plan, patch compris.
      @quantities = PlantedQuantities.new(concept: @concept.recordable, patches: @patches,
                                          items_by_patch: @items_by_patch, isolated_markers: @markers,
                                          markers_by_patch: @markers_by_patch)

      composed_items = @items_by_patch.values.flatten.map { |r| r.recordable.palette_item }.uniq
      availability = NurseryAvailability.for(composed_items, hub: current_hub)
      # Le drapeau « polluant » de l'analyse de sol doit revenir LÀ OÙ L'ON
      # PLANTE : il ne peut pas rester sur son onglet pendant qu'on compose des
      # comestibles (ISC-562).
      soil_samples = @design.recordings.active.where(recordable_type: "SoilSample")
                            .preload(:recordable).map(&:recordable)
      @alerts = ConceptAlerts.new(concept: @concept.recordable, patches: @patches,
                                  items_by_patch: @items_by_patch, availability: availability,
                                  soil_samples: soil_samples)

      # Le rail palette du Concept : les specimens non écartés du projet,
      # dans l'ordre canonique des strates puis alphabétique (PRD §6.2/6.4).
      @rail_items = sort_by_strata(palette_item_recordings.reject { |r| r.recordable.discarded? })
      # #1320 (ISC-1369) — le PRÉVU du rail : la somme des `quantity` des items
      # qu'il affiche. Ce n'est pas une douzième addition de plants — c'est la
      # somme d'une colonne que la palette possède (`PaletteItem#quantity`, la
      # saisie de la vue Quantités) ; le POSÉ, lui, vient de `@quantities`.
      @rail_planned_total = @rail_items.sum { |r| r.recordable.quantity.to_i }

      # Décision 14 (2026-08-12) — l'onglet Temporel n'existe que pour un jardin
      # dont au moins une plante porte une donnée de croissance MESURÉE ; sinon
      # la vue simulerait l'avenir sur des défauts de strate. Voir
      # `PlantGrowth.measured?`. Une URL `?tab=temporal` retombe alors sur le
      # Concept, exactement comme un onglet inconnu.
      @temporal_available = PlantGrowth.measured?(@rail_items.map(&:recordable))
      @tab = "concept" if @tab == "temporal" && !@temporal_available

      prepare_palette_tab if @tab == "palette"
      prepare_temporal_tab if @tab == "temporal"
    end

    # T10 (ISC-535) — le plan en PDF a DÉMÉNAGÉ le 2026-09-11 (epic #1014,
    # Phase 3, ISC-847) : `Projects::PlanPdfsController`, sous
    # `/projects/:project_id/plan.pdf`. Il ne partageait avec l'éditeur que
    # `concept_recording_for` — un document imprimé n'a pas d'onglet.

    private

    # La scène du design : la racine de l'outil `plan` (créée au besoin — ouvrir
    # l'éditeur d'un design qui n'a pas encore de scène doit juste marcher).
    def concept_recording_for(design)
      root = design.tools.find_by(kind: "plan")&.root_recording
      # #1170 (ISC-1072) — MÊME ÉCART GOUVERNÉ QUE `Projects::ConceptionsController`,
      # déclaré au même titre : ISC-950 accepte que le coordinateur POSE la racine
      # de la Conception d'un chantier neuf (refuser rendrait 404 exactement les
      # chantiers dont on parle en réunion). La porte de cet écran reste
      # `design_coordination_for` — un simple lecteur du hub n'y entre pas.
      root ||= ProjectWriteGuarded.action_governed_elsewhere do
        design.install_tool!(kind: "plan", creator: Current.user).root_recording
      end
      raise ActiveRecord::RecordNotFound unless root&.recordable_type == "Concept"
      root
    end

    def palette_item_recordings
      @design.recordings.active.where(recordable_type: "PaletteItem").preload(recordable: { variety: :species })
    end

    def sort_by_strata(recordings)
      recordings.sort_by { |r| [ PaletteItem::STRATA.index(r.recordable.strata) || 99, r.recordable.display_name.downcase ] }
    end

    # L'onglet Palette (ISC-489) : recherche nom+latin, filtres multi-strates,
    # tri strate→alphabétique, et les agrégats « Surface assignée / Quantité »
    # dérivés des compositions (D5 — le tableur lit le dessin, jamais l'inverse).
    # T6 (ISC-525→527) — la vue Temporelle. La scène précalcule TOUS les nombres
    # affichés, image par image : le navigateur joue, il ne modélise pas.
    def prepare_temporal_tab
      @horizon = TemporalScene::HORIZONS.include?(params[:horizon].to_i) ? params[:horizon].to_i : 15
      @mode = params[:mode] == "analysis" ? "analysis" : "presentation"
      records = @design.recordings.active.where(recordable_type: "PlantRecord").preload(:recordable).map(&:recordable)
      @scene = TemporalScene.new(concept: @concept.recordable, patch_recordings: @patches,
                                 items_by_patch: @items_by_patch, markers_by_patch: @markers_by_patch,
                                 horizon: @horizon, planted_on: @design.design_planted_on,
                                 plant_records: records)
    end

    def prepare_palette_tab
      @palette_view = PALETTE_VIEWS.include?(params[:view]) ? params[:view] : "selection"
      @palette_q = params[:q].to_s.strip
      @palette_strata = Array(params[:strata]) & PaletteItem::STRATA
      # #1323 (ISC-1361) — la ligne qu'on vient de créer depuis la modale
      # catalogue : elle se met en évidence le temps qu'on la voie. Un id de
      # recording, rien d'autre — aucune écriture n'en dépend.
      @palette_new_id = params[:new_id].presence&.to_i

      items = palette_item_recordings.to_a
      if @palette_q.present?
        needle = @palette_q.downcase
        items = items.select { |r| "#{r.recordable.display_name} #{r.recordable.name}".downcase.include?(needle) }
      end
      items = items.select { |r| @palette_strata.include?(r.recordable.strata) } if @palette_strata.any?
      @palette_rows = sort_by_strata(items)
      # T8a — la vue Approvisionnement lit la dispo pépinière (+ fraîcheur).
      @availability = NurseryAvailability.for(@palette_rows.map(&:recordable), hub: current_hub) if @palette_view == "supply"
    end
  end
end
