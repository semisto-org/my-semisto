module Legacy
  # Phase 7b (Conceptio) — EXTRACTION de la chaîne Design legacy (design_*) vers
  # les collections attendues par ConceptioImporter#run. Pass-through SELECT * +
  # les règles de réalité du snapshot prod (mêmes principes qu'AcademyExtractor) :
  #
  #   • SOFT-DELETE (M5, décision 2026-07-06) : une ligne `deleted_at IS NOT NULL`
  #     est EXCLUE — un contenu supprimé ne ressuscite pas — et l'exclusion
  #     CASCADE : les enfants d'un parent supprimé sont exclus aussi (sinon leurs
  #     FK resteraient d'éternelles unresolved refs, polluant le gate ISC-227).
  #     Les tables sans deleted_at propre (palettes, plans) ne cascadent QUE sur
  #     leur parent. Tout est compté dans #exclusions — jamais de drop silencieux (M6).
  #
  #   • DOCUMENTS ORPHELINS : 39/45 design_project_documents ont project_id NULL
  #     (artefacts d'import Notion, liens notion.so jamais rattachés). Ils sont
  #     EXTRAITS quand même (pas un soft-delete) : c'est l'importeur qui les compte
  #     à part (#orphans) — distinction M5 (supprimé) vs orphelin (sans destination).
  #
  #   • design_project_clients : le lien client↔projet A une cible depuis V1.x T4
  #     (D8) — `ProjectHolder`, un Contact du CRM rattaché au projet design. Il
  #     n'y a toujours PAS de compte client dans Terranova : c'est My Semisto,
  #     côté Member, qui sert la page du porteur.
  class ConceptioExtractor
    attr_reader :exclusions

    LIVE_PROJECTS = "SELECT id FROM design_projects WHERE deleted_at IS NULL".freeze
    LIVE_PALETTES = "SELECT id FROM design_project_palettes WHERE project_id IN (#{LIVE_PROJECTS})".freeze
    LIVE_PLANS    = "SELECT id FROM design_planting_plans WHERE project_id IN (#{LIVE_PROJECTS})".freeze
    # Annotations : ancrées sur un document (validation legacy) — seuls les
    # documents IMPORTABLES (rattachés à un projet vivant) portent une cible ;
    # une annotation d'un document orphelin est exclue et comptée (M6).
    # `id::text` : design_annotations.document_id est un VARCHAR dans le legacy
    # (FK stringifiée héritée de Notion, comme author_id) — attrapé au run prod.
    LIVE_DOCUMENTS = "SELECT id::text FROM design_project_documents WHERE deleted_at IS NULL AND project_id IN (#{LIVE_PROJECTS})".freeze
    LIVE_QUOTES    = "SELECT id FROM design_quotes WHERE deleted_at IS NULL AND project_id IN (#{LIVE_PROJECTS})".freeze

    def initialize(connection: PlantExtractor.legacy_connection)
      @connection = connection
      @exclusions = {}
    end

    def collections
      {
        projects:      live("design_projects"),
        # Pas de deleted_at propre sur les palettes/plans : cascade projet seulement.
        palettes:      live("design_project_palettes", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        palette_items: live("design_project_palette_items", parent: "palette_id IN (#{LIVE_PALETTES})"),
        plans:         live("design_planting_plans", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        markers:       live("design_plant_markers", parent: "planting_plan_id IN (#{LIVE_PLANS})"),
        # Orphelins (project_id NULL) inclus — comptés côté importeur, pas exclus ici.
        documents:     live("design_project_documents", parent: "(project_id IS NULL OR project_id IN (#{LIVE_PROJECTS}))"),
        meetings:      live("design_project_meetings", parent: "project_id IN (#{LIVE_PROJECTS})"),
        team_members:  live("design_team_members", parent: "project_id IN (#{LIVE_PROJECTS})"),
        timesheets:    live("design_project_timesheets", parent: "project_id IN (#{LIVE_PROJECTS})"),
        annotations:   live("design_annotations", parent: "document_id IN (#{LIVE_DOCUMENTS})"),
        # V1.x T2 (ISC-517) — l'amont : six tables sans deleted_at propre, en
        # cascade sur les projets vivants seulement.
        site_analyses:     live("design_site_analyses", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        methodology_items: live("design_methodology_items", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        analysis_sections: live("design_analysis_sections", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        interviews:        live("design_interviews", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        observation_notes: live("design_observation_notes", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        soil_samples:      live("design_soil_samples", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        # V1.x T3 (D7) — les devis ont un deleted_at propre ; leurs lignes
        # cascadent sur les devis vivants.
        quotes:      live("design_quotes", parent: "project_id IN (#{LIVE_PROJECTS})"),
        quote_lines: live("design_quote_lines", parent: "quote_id IN (#{LIVE_QUOTES})"),
        # V1.x T4 (D8) — le porteur a désormais une cible : ProjectHolder.
        project_clients:      live("design_project_clients", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        client_contributions: live("design_client_contributions", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        # V1.x T9 — le suivi de vie (0 ligne en prod : la chaîne existe pour le
        # jour où il y en aura, elle n'a rien à reprendre aujourd'hui).
        plant_records:    live("design_plant_records", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        interventions:    live("design_interventions", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})"),
        follow_up_visits: live("design_follow_up_visits", soft_delete: false, parent: "project_id IN (#{LIVE_PROJECTS})")
      }
    end

    # Tables du périmètre Design SANS cible v1 (rapport de réconciliation M6) :
    # comptées, jamais importées. `design_project_clients` en est SORTIE en V1.x
    # T4 : le porteur a désormais sa cible (ProjectHolder, D8).
    def unmaterialized
      { "design_calendars" => @connection.select_value("SELECT COUNT(*) FROM design_calendars").to_i }
    end

    # Une table de l'amont peut manquer d'un snapshot legacy plus ancien que la
    # feature (c'est le cas du dump de dév) : on la traite comme vide plutôt que
    # de faire échouer toute l'extraction — et on le DIT dans les exclusions.
    def table?(table)
      @connection.select_value("SELECT to_regclass('#{table}')").present?
    end

    private

    # Lignes vivantes d'une table, avec soft-delete propre optionnel (M5) et
    # cascade parent optionnelle. Comptabilise les exclusions.
    def live(table, soft_delete: true, parent: nil)
      unless table?(table)
        @exclusions["#{table} (absente du snapshot)"] = 0
        return []
      end

      conditions = []
      conditions << "#{table}.deleted_at IS NULL" if soft_delete
      conditions << parent if parent
      where = conditions.any? ? " WHERE #{conditions.join(' AND ')}" : ""
      selected = rows("SELECT * FROM #{table}#{where} ORDER BY id")
      total = @connection.select_value("SELECT COUNT(*) FROM #{table}").to_i
      @exclusions[table] = total - selected.size if total > selected.size
      selected
    end

    def rows(sql)
      @connection.select_all(sql).to_a.map(&:symbolize_keys)
    end
  end
end
