module Legacy
  # Étape 8 — importe les finances de l'ancienne app (Administratio) vers
  # Terranova-2026, en étrangleur idempotent. Orchestre les sous-importeurs
  # (Legacy::Administratio::*) dans l'ORDRE DE DÉPENDANCE — chaînage FK
  # exclusivement via LegacyRef, jamais par clé legacy :
  #
  #   1. bank_connections     → CashAccount            ← racine (caisse + comptes)
  #   2. expenses (+ ventil.) → Expense                ← contacts/projets via LegacyRef
  #   3. expense_notes (+ l.) → Expense (remboursement) ← contacts via LegacyRef
  #   4. revenues             → Revenue                ← contacts/projets via LegacyRef
  #   5. bank_transactions    → Transaction            ← besoin des comptes (FK requise)
  #   6. bank_reconciliations → lien Transaction↔pièce ← besoin mouvements + pièces
  #   7. billing_config       → hubs.settings["legacy_billing"] (1 ligne, couche K)
  #
  # PÉRIMÈTRE — dispositions sans code (matrice LegacyDisposition) :
  #   • expense_categories : PAS de table cible — taxonomie portée par
  #     Expense.category (dénormalisation vérifiée : expenses.category ≡ label) ;
  #   • shop_products / shop_sales / shop_sale_items : module comptoir
  #     d'Administratio PAS ENCORE construit (décision matrice, étape 8) —
  #     AUCUN code ici, volumes (23/64/64) attendus au cadrage comptoir ;
  #   • economic_inputs/outputs (0 lignes), bucket_transactions,
  #     timesheet_service_types (arbitrages ouverts), wallets (balances 0),
  #     marketplace_listings (⛔), bank_matching_rules (0 ligne) : hors périmètre.
  #
  # ORGANISATIONS legacy : l'import est MONO-HUB (patron AcademyImporter). Les
  # 2 organisations du snapshot (Semisto + Yggdrasil — 1 dépense, comptes vides)
  # sont repliées dans le hub du run ; leurs deux connexions « Caisse » fusionnent
  # dans LA caisse du hub (unicité kind=cash par hub).
  #
  # INVARIANTS hérités de Legacy::Importer (par sous-importeur) : idempotence
  # (rejeu×2 = 0 doublon), enrich (ne remplit que les champs vides), FK
  # cross-domaine via LegacyRef + LegacyUnresolvedRef (healing au rejeu),
  # timestamps legacy posés à la création, skip-and-log, Report par table.
  class AdministratioImporter
    attr_reader :hub, :cash_account_importer, :expense_importer, :expense_note_importer,
                :revenue_importer, :transaction_importer, :reconciliation_importer,
                :billing_config_result

    def initialize(hub:)
      @hub = hub
    end

    # Exécute la chaîne dans l'ordre de dépendance. Chaque sous-importeur est
    # rejouable indépendamment ; l'orchestrateur ne fait qu'ordonner. Retourne le
    # récap agrégé ; les instances restent accessibles pour les tallies fins.
    def run(cash_accounts: [], expenses: [], expense_notes: [], revenues: [],
            transactions: [], reconciliations: [], billing_config: [])
      @cash_account_importer   = Administratio::CashAccountImporter.new(hub: hub).tap { |i| i.run(cash_accounts) }
      @expense_importer        = Administratio::ExpenseImporter.new(hub: hub).tap { |i| i.run(expenses) }
      @expense_note_importer   = Administratio::ExpenseNoteImporter.new(hub: hub).tap { |i| i.run(expense_notes) }
      @revenue_importer        = Administratio::RevenueImporter.new(hub: hub).tap { |i| i.run(revenues) }
      # Les mouvements dépendent des comptes (FK requise) ; le rapprochement
      # dépend des mouvements ET des pièces → joués en fin de chaîne.
      @transaction_importer    = Administratio::TransactionImporter.new(hub: hub).tap { |i| i.run(transactions) }
      @reconciliation_importer = Administratio::ReconciliationImporter.new(hub: hub).tap { |i| i.run(reconciliations) }
      @billing_config_result   = apply_billing_config(billing_config)

      Rails.logger.info("[Legacy::AdministratioImporter] #{summary}")
      summary
    end

    # Récap agrégé : Report par table + diagnostics propres au domaine.
    def summary
      {
        cash_accounts:   cash_account_importer&.report&.to_h,
        expenses:        expense_importer&.report&.to_h,
        expense_notes:   expense_note_importer&.report&.to_h,
        revenues:        revenue_importer&.report&.to_h,
        transactions:    transaction_importer&.report&.to_h,
        reconciliations: reconciliation_importer&.report&.to_h,
        billing_config:  billing_config_result,
        diagnostics: {
          reconciliation_links_set:  reconciliation_importer&.links_set,
          expense_multi_allocations: expense_importer&.multi_allocations,
          expense_total_mismatches:  expense_importer&.total_mismatches,
          revenue_total_mismatches:  revenue_importer&.total_mismatches,
          poles_unmapped: [ cash_account_importer, expense_importer, expense_note_importer,
                            revenue_importer, transaction_importer, reconciliation_importer ]
                            .compact.sum(&:poles_unmapped)
        }
      }
    end

    private

    # billing_config legacy (1 ligne : hourly_rate + asbl_support_rate — tarifs
    # devis Design, couche K) → hubs.settings["legacy_billing"]. Idempotent :
    # jamais réécrit si déjà posé (la prod vivante fait foi). Les taux de TVA du
    # hub, eux, relèvent d'ISC-222 (hubs.vat_rates), pas de cette table.
    def apply_billing_config(rows)
      row = Array(rows).first&.symbolize_keys
      return "absent" if row.nil?
      return "déjà posé" if hub.settings["legacy_billing"].present?
      hub.update!(settings: hub.settings.merge(
        "legacy_billing" => {
          "hourly_rate"       => row[:hourly_rate].to_s,
          "asbl_support_rate" => row[:asbl_support_rate].to_s
        }
      ))
      "posé"
    end
  end
end
