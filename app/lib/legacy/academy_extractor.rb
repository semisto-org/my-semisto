module Legacy
  # Phase 6b.4 (run réel 2026-07-06) — EXTRACTION de la chaîne Academy legacy vers
  # les collections attendues par AcademyImporter#run. Pass-through SELECT * +
  # deux règles de réalité découvertes sur le snapshot prod :
  #
  #   • SOFT-DELETE (M5, décision 2026-07-06) : l'ancienne app soft-delete à grande
  #     échelle (31/74 trainings, 50/302 registrations, 27/54 locations…). Une ligne
  #     `deleted_at IS NOT NULL` est EXCLUE — un contenu supprimé ne ressuscite pas —
  #     et l'exclusion CASCADE : les enfants d'un parent supprimé sont exclus aussi
  #     (sinon leurs FK resteraient d'éternelles unresolved refs, polluant le gate
  #     ISC-227 « unresolved vide au cutover »). Tout est compté dans #exclusions
  #     pour le rapport de réconciliation — jamais de drop silencieux (M6).
  #
  #   • PACKS pré-joints : TrainingPackImporter attend `:items` (tableau
  #     {participant_category_id:, quantity:}) agrégé depuis academy_training_pack_items.
  class AcademyExtractor
    attr_reader :exclusions

    def initialize(connection: PlantExtractor.legacy_connection)
      @connection = connection
      @exclusions = {}
    end

    def collections
      {
        locations:     live("academy_training_locations"),
        types:         live("academy_training_types"),
        holidays:      rows("SELECT * FROM academy_holidays ORDER BY id"), # pas de deleted_at
        trainings:     live("academy_trainings"),
        categories:    live("academy_participant_categories"),
        sessions:      live("academy_training_sessions", parent: { column: "training_id", table: "academy_trainings" }),
        registrations: live("academy_training_registrations", parent: { column: "training_id", table: "academy_trainings" }),
        attendances:   attendances,
        feedbacks:     rows("SELECT * FROM academy_session_feedbacks ORDER BY id"), # 0 ligne au snapshot
        packs:         packs_with_items,
        registration_packs: rows("SELECT * FROM academy_registration_packs ORDER BY id"), # 0 ligne au snapshot
        # Documents de formation (Phase 9.4) — enfants d'une formation, même cascade
        # soft-delete. (À confirmer au run réel : si la table n'a pas de deleted_at,
        # basculer sur un `rows(...)` simple — importeur & tests indépendants de ceci.)
        documents:     live("academy_training_documents", parent: { column: "training_id", table: "academy_trainings" })
      }
    end

    # Volet finances (RegistrationFinancesImporter) : les inscriptions VIVANTES
    # (même cascade que #collections) jointes à leur registration_item unique
    # (catégorie + tarif — 1 ligne par inscription au snapshot 2026-07-06).
    def finances
      rows(<<~SQL)
        SELECT r.*, i.participant_category_id, i.unit_price, i.discount_percent, i.subtotal
        FROM academy_training_registrations r
        LEFT JOIN academy_registration_items i ON i.registration_id = r.id
        WHERE r.deleted_at IS NULL
          AND r.training_id IN (SELECT id FROM academy_trainings WHERE deleted_at IS NULL)
        ORDER BY r.id
      SQL
    end

    # Backlog d'idées d'activités (IdeaNote, hub-scopé). Soft-delete respecté
    # (M5) — 0 exclusion au snapshot 2026-07-06, la règle reste par sûreté.
    def idea_notes
      live("academy_idea_notes")
    end

    private

    # Lignes vivantes d'une table à deleted_at, avec cascade optionnelle sur un
    # parent lui-même soft-deletable. Comptabilise les exclusions.
    def live(table, parent: nil)
      conditions = [ "#{table}.deleted_at IS NULL" ]
      if parent
        conditions << "#{table}.#{parent[:column]} IN (SELECT id FROM #{parent[:table]} WHERE deleted_at IS NULL)"
      end
      selected = rows("SELECT * FROM #{table} WHERE #{conditions.join(' AND ')} ORDER BY id")
      total = @connection.select_value("SELECT COUNT(*) FROM #{table}").to_i
      @exclusions[table] = total - selected.size if total > selected.size
      selected
    end

    # Présences : pas de deleted_at propre, mais cascade sur inscription ET séance
    # vivantes (une présence d'une inscription supprimée n'a pas de sens à importer).
    def attendances
      selected = rows(<<~SQL)
        SELECT a.* FROM academy_training_attendances a
        WHERE a.registration_id IN (
          SELECT r.id FROM academy_training_registrations r
          WHERE r.deleted_at IS NULL
            AND r.training_id IN (SELECT id FROM academy_trainings WHERE deleted_at IS NULL)
        )
        AND a.session_id IN (
          SELECT s.id FROM academy_training_sessions s
          WHERE s.deleted_at IS NULL
            AND s.training_id IN (SELECT id FROM academy_trainings WHERE deleted_at IS NULL)
        )
        ORDER BY a.id
      SQL
      total = @connection.select_value("SELECT COUNT(*) FROM academy_training_attendances").to_i
      @exclusions["academy_training_attendances"] = total - selected.size if total > selected.size
      selected
    end

    def packs_with_items
      items = rows("SELECT * FROM academy_training_pack_items ORDER BY id").group_by { |i| i[:pack_id] }
      rows("SELECT * FROM academy_training_packs ORDER BY id").map do |pack|
        pack.merge(items: items.fetch(pack[:id], []))
      end
    end

    def rows(sql)
      @connection.select_all(sql).to_a.map(&:symbolize_keys)
    end
  end
end
