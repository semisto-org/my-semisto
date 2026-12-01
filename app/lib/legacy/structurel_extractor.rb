module Legacy
  # Étape « structurel + knowledge + stratégie » — EXTRACTION du legacy
  # collaboration (lot D « structurel »), de la base de connaissances (lot B) et
  # de la stratégie (Q4 2026-07-06, archive aplatie) vers les collections
  # attendues par StructurelImporter / KnowledgeImporter / StrategyArchiveImporter.
  # Pass-through SELECT * + règles de réalité du snapshot prod :
  #
  #   • SOFT-DELETE (M5) : `deleted_at IS NOT NULL` → EXCLU, avec CASCADE sur les
  #     enfants (album supprimé → ses médias ; commentaire de délibération
  #     supprimé → ses réactions). Seules les tables qui ONT la colonne sont
  #     filtrées : events, event_types (libellé seulement, cf. plus bas), albums,
  #     album_media_items, strategy_deliberation_comments. Les autres tables du
  #     périmètre n'ont PAS de deleted_at (guilds, pole_projects, task_lists,
  #     tasks, actions, posts, idea_*, project_memberships, timesheets,
  #     knowledge_*, strategy_* hors comments) — rien à cascader.
  #     Tout est compté dans #exclusions — jamais de drop silencieux (M6).
  #
  #   • DÉDOUBLONNAGE timesheets (≠ M5) : les 711 lignes racine
  #     `projectable_type='Design::Project'` sont des DUPLICATS EXACTS de
  #     `design_project_timesheets` (711/711 vérifiés sur projet+date+heures+
  #     membre au snapshot 2026-07-06), déjà importées par Conceptio. Les
  #     réimporter doublerait les heures Design. Exclues ici, comptées dans
  #     #deduplicated (distinct de #exclusions : rien n'est perdu, la donnée est
  #     déjà dans la cible via LegacyRef("design_project_timesheets")).
  #
  #   • PRÉ-JOINTURES (patron Administratio) : le libellé du type d'événement
  #     (event_types.label → :event_type_label, joint même si le TYPE est
  #     soft-deleted — un libellé reste un libellé) et le libellé du type de
  #     prestation (timesheet_service_types.label → :service_type_label) sont
  #     joints à l'extraction — l'importeur ne retouche jamais la base legacy.
  #     Idem stratégie : le titre de la délibération est joint aux propositions
  #     et frameworks (:deliberation_title) pour les titres de documents.
  class StructurelExtractor
    attr_reader :exclusions, :deduplicated

    LIVE_ALBUMS   = "SELECT id FROM albums WHERE deleted_at IS NULL".freeze
    LIVE_COMMENTS = "SELECT id FROM strategy_deliberation_comments WHERE deleted_at IS NULL".freeze

    def initialize(connection: PlantExtractor.legacy_connection)
      @connection = connection
      @exclusions = {}
      @deduplicated = 0
    end

    # Collections du lot « structurel », prêtes pour StructurelImporter#run.
    def collections
      {
        guilds:              live("guilds", soft_delete: false),
        guild_documents:     live("guild_documents", soft_delete: false),
        pole_projects:       live("pole_projects", soft_delete: false),
        project_memberships: live("project_memberships", soft_delete: false),
        task_lists:          live("task_lists", soft_delete: false),
        tasks:               live("tasks", soft_delete: false),
        actions:             live("actions", soft_delete: false),
        events:              events,
        posts:               live("posts", soft_delete: false),
        albums:              live("albums"),
        album_media_items:   live("album_media_items", parent: "album_id IN (#{LIVE_ALBUMS})"),
        idea_lists:          live("idea_lists", soft_delete: false),
        idea_items:          live("idea_items", soft_delete: false),
        timesheets:          timesheets
      }
    end

    # Collections du lot B (Knowledge), prêtes pour KnowledgeImporter#run.
    def knowledge_collections
      {
        sections: rows("SELECT * FROM knowledge_sections ORDER BY position, id"),
        topics:   live("knowledge_topics", soft_delete: false)
      }
    end

    # Collections Q4 (Stratégie), prêtes pour StrategyArchiveImporter#run.
    def strategy_collections
      {
        deliberations:          live("strategy_deliberations", soft_delete: false),
        proposals:              rows("SELECT p.*, d.title AS deliberation_title FROM strategy_proposals p LEFT JOIN strategy_deliberations d ON d.id = p.deliberation_id ORDER BY p.id"),
        frameworks:             rows("SELECT f.*, d.title AS deliberation_title FROM strategy_frameworks f LEFT JOIN strategy_deliberations d ON d.id = f.deliberation_id ORDER BY f.id"),
        resources:              live("strategy_resources", soft_delete: false),
        axes:                   live("strategy_axes", soft_delete: false),
        key_results:            rows("SELECT * FROM strategy_key_results ORDER BY axis_id, position, id"),
        deliberation_comments:  live("strategy_deliberation_comments"),
        deliberation_deciders:  live("strategy_deliberation_deciders", soft_delete: false),
        proposal_versions:      rows("SELECT * FROM strategy_proposal_versions ORDER BY proposal_id, version"),
        reactions:              live("strategy_reactions", soft_delete: false),
        comment_reactions:      live("strategy_comment_reactions", soft_delete: false, parent: "comment_id IN (#{LIVE_COMMENTS})") # pas de deleted_at propre — cascade M5 via les commentaires vivants
      }
    end

    # Tables du périmètre SANS cible v1 ou à cible différée (rapport de
    # réconciliation M6) : comptées, jamais importées ici.
    #   • flux dérivés (la nouvelle app régénère) : subscriptions, notifications,
    #     activity_events — et 0 ligne au snapshot : comments, reactions,
    #     mentions, chat_messages, post_its, hill_chart_snapshots,
    #     event_attendees, event_action_items, knowledge_comments ;
    #   • pertes actées lot B : knowledge_topic_revisions, knowledge_topic_editors,
    #     knowledge_bookmarks (le dump 2026-07-06 les conserve) ;
    #   • Phase 11 (décision 11.1) : notion_records, notion_assets, notes racine.
    UNMATERIALIZED_TABLES = %w[
      subscriptions notifications activity_events
      comments reactions mentions chat_messages post_its hill_chart_snapshots
      event_attendees event_action_items knowledge_comments
      knowledge_topic_revisions knowledge_topic_editors knowledge_bookmarks
      notion_records notion_assets notes
    ].freeze

    def unmaterialized
      UNMATERIALIZED_TABLES.index_with { |t| @connection.select_value("SELECT COUNT(*) FROM #{t}").to_i }
    end

    private

    # events + libellé du type pré-joint (M5 sur events.deleted_at ; le libellé
    # d'un type soft-deleted reste joint — c'est une donnée d'affichage, pas une
    # résurrection du référentiel).
    def events
      selected = rows(<<~SQL)
        SELECT events.*, event_types.label AS event_type_label
        FROM events LEFT JOIN event_types ON event_types.id = events.event_type_id
        WHERE events.deleted_at IS NULL ORDER BY events.id
      SQL
      count_exclusions("events", selected.size)
      selected
    end

    # timesheets racine + libellé de prestation pré-joint. Design::Project exclu
    # (dédoublonnage Conceptio, cf. en-tête) — compté dans #deduplicated.
    def timesheets
      @deduplicated = @connection.select_value("SELECT COUNT(*) FROM timesheets WHERE projectable_type = 'Design::Project'").to_i
      rows(<<~SQL)
        SELECT t.*, st.label AS service_type_label
        FROM timesheets t LEFT JOIN timesheet_service_types st ON st.id = t.service_type_id
        WHERE t.projectable_type IS DISTINCT FROM 'Design::Project' ORDER BY t.id
      SQL
    end

    # Lignes vivantes d'une table, avec soft-delete propre optionnel (M5) et
    # cascade parent optionnelle. Comptabilise les exclusions.
    def live(table, soft_delete: true, parent: nil)
      conditions = []
      conditions << "#{table}.deleted_at IS NULL" if soft_delete
      conditions << parent if parent
      where = conditions.any? ? " WHERE #{conditions.join(' AND ')}" : ""
      selected = rows("SELECT * FROM #{table}#{where} ORDER BY id")
      count_exclusions(table, selected.size)
      selected
    end

    def count_exclusions(table, selected_size)
      total = @connection.select_value("SELECT COUNT(*) FROM #{table}").to_i
      @exclusions[table] = total - selected_size if total > selected_size
    end

    def rows(sql)
      @connection.select_all(sql).to_a.map(&:symbolize_keys)
    end
  end
end
