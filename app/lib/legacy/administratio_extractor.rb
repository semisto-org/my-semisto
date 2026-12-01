module Legacy
  # Étape 8 — EXTRACTION des finances legacy vers les collections attendues par
  # AdministratioImporter#run. Pass-through SELECT * + règles de réalité du
  # snapshot prod (patron AcademyExtractor) :
  #
  #   • SOFT-DELETE (M5, cascade) : `deleted_at IS NOT NULL` est EXCLU (expenses
  #     7, revenues 4, expense_notes 0 au snapshot 2026-07-06) et l'exclusion
  #     CASCADE : les rapprochements d'une pièce supprimée sont exclus aussi
  #     (1 ligne au snapshot). Tout est compté dans #exclusions — jamais de drop
  #     silencieux (M6). bank_connections/bank_transactions n'ont pas de
  #     deleted_at → tout passe.
  #
  #   • PRÉ-JOINTURES : ExpenseImporter attend `:allocations` (ventilation par
  #     projet — expense_project_allocations) et ExpenseNoteImporter attend
  #     `:lines` (expense_note_lines), agrégées par parent.
  #
  # NON EXTRAIT (dispositions sans code — cf. AdministratioImporter) :
  #   • expense_categories : dénormalisées dans expenses.category (≡ label,
  #     vérifié 512/512 au snapshot) — la taxonomie voyage avec les dépenses ;
  #   • shop_products/shop_sales/shop_sale_items : module comptoir pas encore
  #     construit côté cible — extraction au cadrage comptoir (étape 8) ;
  #   • bank_matching_rules (0 ligne), economic_* (0), bucket_transactions,
  #     timesheet_service_types, wallets, marketplace_listings (⛔) : hors
  #     périmètre (arbitrages matrice).
  class AdministratioExtractor
    attr_reader :exclusions

    def initialize(connection: PlantExtractor.legacy_connection)
      @connection = connection
      @exclusions = {}
    end

    def collections
      {
        cash_accounts:   rows("SELECT * FROM bank_connections ORDER BY id"),
        expenses:        expenses_with_allocations,
        expense_notes:   notes_with_lines,
        revenues:        live("revenues"),
        transactions:    rows("SELECT * FROM bank_transactions ORDER BY id"),
        reconciliations: reconciliations,
        billing_config:  rows("SELECT * FROM billing_config ORDER BY id")
      }
    end

    private

    # Lignes vivantes d'une table à deleted_at. Comptabilise les exclusions.
    def live(table)
      selected = rows("SELECT * FROM #{table} WHERE deleted_at IS NULL ORDER BY id")
      count_exclusions(table, selected.size)
      selected
    end

    # Dépenses vivantes, pré-jointes à leur ventilation par projet. Les
    # ventilations d'une dépense supprimée sont exclues en cascade (comptées).
    def expenses_with_allocations
      allocations = rows(<<~SQL).group_by { |a| a[:expense_id] }
        SELECT a.* FROM expense_project_allocations a
        WHERE a.expense_id IN (SELECT id FROM expenses WHERE deleted_at IS NULL)
        ORDER BY a.id
      SQL
      count_exclusions("expense_project_allocations", allocations.values.sum(&:size))
      live("expenses").map { |expense| expense.merge(allocations: allocations.fetch(expense[:id], [])) }
    end

    # Notes de frais vivantes, pré-jointes à leurs lignes (cascade comptée).
    def notes_with_lines
      lines = rows(<<~SQL).group_by { |l| l[:expense_note_id] }
        SELECT l.* FROM expense_note_lines l
        WHERE l.expense_note_id IN (SELECT id FROM expense_notes WHERE deleted_at IS NULL)
        ORDER BY l.position, l.id
      SQL
      count_exclusions("expense_note_lines", lines.values.sum(&:size))
      live("expense_notes").map { |note| note.merge(lines: lines.fetch(note[:id], [])) }
    end

    # Rapprochements dont la pièce (Expense/Revenue) est VIVANTE — le
    # rapprochement d'une pièce supprimée serait une éternelle unresolved ref.
    def reconciliations
      selected = rows(<<~SQL)
        SELECT br.* FROM bank_reconciliations br
        WHERE NOT EXISTS (
          SELECT 1 FROM expenses e
          WHERE br.reconcilable_type = 'Expense' AND e.id = br.reconcilable_id AND e.deleted_at IS NOT NULL
        )
        AND NOT EXISTS (
          SELECT 1 FROM revenues r
          WHERE br.reconcilable_type = 'Revenue' AND r.id = br.reconcilable_id AND r.deleted_at IS NOT NULL
        )
        ORDER BY br.id
      SQL
      count_exclusions("bank_reconciliations", selected.size)
      selected
    end

    def count_exclusions(table, kept)
      total = @connection.select_value("SELECT COUNT(*) FROM #{table}").to_i
      @exclusions[table] = total - kept if total > kept
    end

    def rows(sql)
      @connection.select_all(sql).to_a.map(&:symbolize_keys)
    end
  end
end
