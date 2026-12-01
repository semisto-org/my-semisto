module Legacy
  module Administratio
    # Étape 8 — `revenues` → `Revenue` (hub-scopé).
    #
    # Mapping des colonnes legacy :
    #   label     → name          category → category (verbatim)
    #   date      → date          paid_at  → received_at (encaissement)
    #   status    → verbatim (mêmes clés : draft/confirmed/received)
    #   payment_method (texte libre legacy) : Virement/transfer → bank_transfer ·
    #   Caisse → cash (le modèle cible CRÉDITE la caisse du TTC — la connexion
    #   caisse legacy n'avait AUCUN mouvement, pas de double compte) · stripe →
    #   bank_card · Punchpass/Open Collective/vide (69 lignes) → other
    #   vat_rate : « 21% »/« 6% »/« 0% » → 21/6/0 · « N/A »/vide → taux retrouvé
    #   depuis vat_21/vat_6, sinon exempt
    #   amount_excl_vat → amount_excl_vat_cents (exacts) ; TVA/TTC RECALCULÉS par
    #   le modèle. La colonne legacy `amount` est ABANDONNÉE : incohérente au
    #   snapshot (64 lignes où amount = HT alors que vat_21 > 0) — la paire
    #   fiable est (HT, TVA comptabilisée) et l'écart TTC recalculé vs HT+TVA
    #   legacy est compté (#total_mismatches) + journalisé
    #   contact_id → Contact via LegacyRef · pole → Pole (design_studio →
    #   design_lab) · projectable → project (via LegacyRef, cf. BaseImporter)
    #
    # PRÉSERVÉ EN NOTES (aucun champ cible) : description, invoice_url (59
    # lignes), stripe_payment_intent_id (ID externe M4, 4 lignes — JAMAIS perdu),
    # contribution_semisto_amount (3 lignes ≠ 0), revenue_type
    # (academy_registration, 4 lignes). notion_id : non porté (précédent Planto),
    # mapping conservé par LegacyRef + archive-gel.
    class RevenueImporter < BaseImporter
      PAYMENT_METHODS = {
        "virement" => "bank_transfer",
        "transfer" => "bank_transfer",
        "caisse"   => "cash",
        "stripe"   => "bank_card"
      }.freeze

      NUMERIC_VAT = %w[0 6 12 21].freeze

      attr_reader :total_mismatches

      def initialize(hub:)
        @total_mismatches = 0
        super(hub: hub)
      end

      def legacy_table = "revenues"
      def target_class = Revenue

      private

      def attributes(row)
        ht = cents(row[:amount_excl_vat])
        {
          name: row[:label].presence || "Recette legacy ##{row[:id]}",
          category: row[:category].presence,
          status: row[:status].presence || "draft",
          payment_method: PAYMENT_METHODS.fetch(row[:payment_method].to_s.downcase.strip, "other"),
          vat_rate: vat_rate(row),
          amount_excl_vat_cents: (ht if ht&.nonzero?),
          date: row[:date],
          received_at: row[:paid_at],
          contact: resolve_contact(row, :contact_id),
          pole: resolve_pole(row[:pole]),
          project: resolve_projectable(row, type: row[:projectable_type], legacy_id: row[:projectable_id]),
          notes: Legacy::Importer.rich_body(composed_notes(row))
        }.compact
      end

      def create_only_attributes(_row) = { hub: hub }

      # Fidélité au centime : TTC recalculé vs HT + TVA legacy (vat_21 + vat_6).
      def after_import_row(record, row, _ref)
        ht = cents(row[:amount_excl_vat])
        return if ht.nil?
        legacy_total = ht + cents(row[:vat_21]).to_i + cents(row[:vat_6]).to_i
        return if record.total_incl_vat_cents == legacy_total
        @total_mismatches += 1
        Rails.logger.warn("[Legacy::Administratio] revenues##{row[:id]} : TTC recalculé #{record.total_incl_vat_cents} ≠ HT+TVA legacy #{legacy_total} (cents)")
      end

      def vat_rate(row)
        rate = row[:vat_rate].to_s.delete("%").strip
        return rate if NUMERIC_VAT.include?(rate)
        return "21" if positive?(row[:vat_21])
        return "6"  if positive?(row[:vat_6])
        "exempt"
      end

      def composed_notes(row)
        parts = [ row[:notes].presence, row[:description].presence ]
        parts << "Facture (legacy) : #{row[:invoice_url]}" if row[:invoice_url].present?
        parts << "Stripe payment intent : #{row[:stripe_payment_intent_id]}" if row[:stripe_payment_intent_id].present?
        if positive?(row[:contribution_semisto_amount])
          parts << "Contribution Semisto (legacy) : #{format("%.2f", BigDecimal(row[:contribution_semisto_amount].to_s))} €"
        end
        parts << "Type legacy : #{row[:revenue_type]}" if row[:revenue_type].present?
        parts.compact.join("\n").presence
      end
    end
  end
end
