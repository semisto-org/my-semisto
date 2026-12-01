module Legacy
  module Administratio
    # Étape 8 — `expenses` (pré-jointes à leurs `expense_project_allocations`) →
    # `Expense` (hub-scopé).
    #
    # Mapping des colonnes legacy :
    #   name / notes / supplier / paid_by / reimbursed / invoice_date /
    #   payment_date / status / billing_zone   → verbatim (mêmes clés/enums)
    #   category (≡ expense_categories.label, dénormalisation vérifiée au
    #   snapshot : 512/512 identiques)          → Expense.category (chaîne — la
    #   cible n'a pas de table catégorie : taxonomie portée par les valeurs)
    #   expense_type                            → mappé (mêmes 4 clés au snapshot ;
    #   les clés legacy étendues → taxes/financial/exceptional/other)
    #   payment_type : card_triodos → bank_card · transfer_triodos →
    #   bank_transfer · cash → cash · member & reimbursement_michael →
    #   reimbursement · stripe_fee/vide (471 lignes) → other
    #   vat_rate : 0/6/12/21/intracom verbatim · « na »/vide → taux retrouvé
    #   depuis la TVA comptabilisée (vat_21/vat_12/vat_6), sinon exempt
    #   amount_excl_vat                         → amount_excl_vat_cents (exacts) ;
    #   TVA et TTC RECALCULÉS par le modèle (compute_totals, mono-taux) — les
    #   écarts au centime vs total legacy (multi-taux, ~14 lignes) sont comptés
    #   (#total_mismatches) et journalisés, jamais silencieux
    #   supplier_contact_id                     → Contact via LegacyRef "contacts"
    #   poles[0]                                → Pole du hub (cf. BaseImporter)
    #   projectable OU allocation unique        → project (via LegacyRef ;
    #   pole_projects pas encore importé → unresolved!, pattern voulu)
    #   ventilation MULTI-projets (29 dépenses) → non représentable (1 projet par
    #   dépense) : projet laissé vide, détail INTÉGRAL préservé en notes, compté
    #   (#multi_allocations)
    #
    # PERDU (documenté) : billable_to_client / rebilling_status (pas de clients
    # dans Terranova — replié en notes), reimbursement_date (en notes),
    # eu_vat_rate/eu_vat_amount (autoliquidation — en notes), notion_id (ID
    # externe M4 : précédent Planto — non porté, la table legacy reste en
    # archive-gel et LegacyRef garde le mapping).
    class ExpenseImporter < BaseImporter
      EXPENSE_TYPES = {
        "services_and_goods"          => "services_and_goods",
        "salaries"                    => "salaries",
        "merchandise"                 => "merchandise",
        "other"                       => "other",
        "corporate_tax"               => "taxes",
        "taxes_and_duties"            => "taxes",
        "financial_expenses"          => "financial",
        "exceptional_expenses"        => "exceptional",
        "provisions_and_depreciation" => "other"
      }.freeze

      PAYMENT_TYPES = {
        "card_triodos"          => "bank_card",
        "transfer_triodos"      => "bank_transfer",
        "cash"                  => "cash",
        "reimbursement_michael" => "reimbursement",
        "member"                => "reimbursement",
        "stripe_fee"            => "other"
      }.freeze

      NUMERIC_VAT = %w[0 6 12 21].freeze

      REBILLING_LABELS = { "to_invoice" => "à facturer", "invoiced" => "facturée" }.freeze

      # Diagnostics par run : ventilations multi-projets (projet non posé) et
      # totaux TTC legacy ≠ TTC recalculé (multi-taux replié sur un taux).
      attr_reader :multi_allocations, :total_mismatches

      def initialize(hub:)
        @multi_allocations = 0
        @total_mismatches = 0
        super(hub: hub)
      end

      def legacy_table = "expenses"
      def target_class = Expense

      private

      def attributes(row)
        ht = cents(row[:amount_excl_vat])
        {
          name: row[:name].presence || row[:supplier].presence || row[:category].presence || "Dépense legacy ##{row[:id]}",
          category: row[:category].presence,
          expense_type: EXPENSE_TYPES.fetch(row[:expense_type].to_s, "other"),
          billing_zone: row[:billing_zone].presence || "belgium",
          status: row[:status].presence || "processing",
          payment_type: PAYMENT_TYPES.fetch(row[:payment_type].to_s, "other"),
          vat_rate: vat_rate(row),
          amount_excl_vat_cents: (ht if ht&.nonzero?),
          invoice_date: row[:invoice_date],
          payment_date: row[:payment_date],
          paid_by: row[:paid_by].presence,
          reimbursed: (true if row[:reimbursed] == true),
          supplier: row[:supplier].presence,
          supplier_contact: resolve_contact(row, :supplier_contact_id),
          pole: resolve_pole(first_pole_key(row[:poles])),
          project: resolve_project(row),
          notes: Legacy::Importer.rich_body(composed_notes(row))
        }.compact
      end

      def create_only_attributes(_row) = { hub: hub }

      # Fidélité au centime : TTC recalculé (HT + HT×taux) ≠ TTC legacy → compté
      # + journalisé (multi-taux legacy replié — cf. note du modèle Expense).
      # HEALING (rejeu) : le projet, résolu à la création seulement, se répare ici
      # quand son domaine porteur (pole_projects…) a été importé APRÈS les dépenses
      # — c'est le propre de l'étrangleur (constaté au run réel 2026-07-06 : 4 refs
      # résolvables restaient pendantes après la passe de réconciliation).
      def after_import_row(record, row, _ref)
        heal_project(record, row)
        legacy_total = cents(row[:total_incl_vat])
        return if legacy_total.nil? || record.total_incl_vat_cents == legacy_total
        @total_mismatches += 1
        Rails.logger.warn("[Legacy::Administratio] expenses##{row[:id]} : TTC recalculé #{record.total_incl_vat_cents} ≠ TTC legacy #{legacy_total} (cents)")
      end

      # Regard direct (jamais de resolve!/unresolved! ici : pas de double comptage,
      # pas de re-log) : si la cible est désormais mappée, on répare, sinon on
      # laisse la ref pendante existante faire foi.
      def heal_project(record, row)
        return if record.project.present?

        type, legacy_id =
          if row[:projectable_type].present?
            [ row[:projectable_type], row[:projectable_id] ]
          else
            allocations = Array(row[:allocations]).map(&:symbolize_keys)
            return unless allocations.size == 1
            [ allocations.first[:projectable_type], allocations.first[:projectable_id] ]
          end
        table = PROJECTABLE_TABLES[type.to_s]
        return if table.nil? || legacy_id.blank?

        project = project_from(LegacyRef.for(table, legacy_id)&.new_record)
        record.update!(project: project) if project
      end

      # Taux : verbatim quand numérique/intracom ; « na »/vide → retrouvé depuis
      # la TVA réellement comptabilisée, sinon exempt (aucune TVA à décompter).
      def vat_rate(row)
        rate = row[:vat_rate].to_s.strip
        return rate if NUMERIC_VAT.include?(rate) || rate == "intracom"
        return "21" if positive?(row[:vat_21])
        return "12" if positive?(row[:vat_12])
        return "6"  if positive?(row[:vat_6])
        "exempt"
      end

      # Projet : le projectable direct fait foi ; sinon une ventilation UNIQUE
      # désigne le projet ; une ventilation multiple n'est pas représentable
      # (projet vide, détail en notes, compté).
      def resolve_project(row)
        if row[:projectable_type].present?
          return resolve_projectable(row, type: row[:projectable_type], legacy_id: row[:projectable_id])
        end
        allocations = Array(row[:allocations]).map(&:symbolize_keys)
        case allocations.size
        when 0 then nil
        when 1
          alloc = allocations.first
          resolve_projectable(row, type: alloc[:projectable_type], legacy_id: alloc[:projectable_id],
                                   fk_column: "expense_project_allocations.projectable_id")
        else
          @multi_allocations += 1
          nil
        end
      end

      def composed_notes(row)
        parts = [ row[:notes].presence ]
        parts << "Refacturable client (legacy)" if row[:billable_to_client] == true
        if (label = REBILLING_LABELS[row[:rebilling_status].to_s])
          parts << "Refacturation client (legacy) : #{label}"
        end
        parts << "Remboursé le #{row[:reimbursement_date]} (legacy)" if row[:reimbursement_date].present?
        if positive?(row[:eu_vat_amount])
          parts << "TVA UE autoliquidée (legacy) : #{euros(row[:eu_vat_amount])} € (taux #{row[:eu_vat_rate].presence || "?"})"
        end
        parts.concat(allocation_lines(row))
        parts.compact.join("\n").presence
      end

      # Le détail de la ventilation multi-projets est préservé ICI (montants au
      # centime compris) puisque la cible ne porte qu'un projet par dépense.
      def allocation_lines(row)
        allocations = Array(row[:allocations]).map(&:symbolize_keys)
        return [] if allocations.size < 2
        [ "Ventilation legacy sur #{allocations.size} projets :" ] + allocations.map do |a|
          note = a[:notes].presence
          "- #{a[:projectable_type]} ##{a[:projectable_id]} : #{euros(a[:amount])} €#{" — #{note}" if note}"
        end
      end

      def euros(value) = format("%.2f", BigDecimal(value.to_s))
    end
  end
end
