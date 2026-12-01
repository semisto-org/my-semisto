module Legacy
  module Conceptio
    # 7b.4-V1.x T3 (ISC-520, D7) — `design_quotes` → `Quote` (recordable).
    #
    # RÉALITÉ DU SNAPSHOT : 24 devis pour 7 lignes. La plupart des devis
    # arrivent donc SANS leur détail. Leurs montants d'origine sont conservés en
    # repli (`legacy_subtotal_cents` / `legacy_total_cents`) et l'écran le DIT —
    # afficher 0 € sur un devis de 4 000 € serait pire que de ne rien importer.
    #
    # Statuts legacy (chaîne libre) : tout ce qui n'est ni « envoyé » ni
    # « accepté » retombe en brouillon.
    class QuoteImporter < BaseImporter
      SENT = %w[sent envoye envoyé].freeze
      ACCEPTED = %w[accepted accepte accepté signed signe signé].freeze

      def legacy_table = "design_quotes"
      def target_class = Quote

      private

      def attributes(row)
        { status: status_for(row), client_comment: row[:client_comment].presence,
          legacy_subtotal_cents: cents(row[:subtotal]), legacy_total_cents: cents(row[:total]) }.compact
      end

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        quote = Quote.new(
          version: row[:version].to_i.positive? ? row[:version].to_i : 1,
          status: attrs[:status] || "draft",
          vat_rate: vat_rate_for(row, project),
          sent_on: row[:sent_at].presence,
          accepted_on: row[:accepted_at].presence,
          valid_until: row[:valid_until].presence,
          client_comment: attrs[:client_comment],
          legacy_subtotal_cents: attrs[:legacy_subtotal_cents],
          legacy_total_cents: attrs[:legacy_total_cents],
          **timestamp_attributes(row)
        )
        Recording.compose!(
          bucket: project, creator: creator, recordable: quote,
          title: row[:title].presence || I18n.t("conceptio.quotes.default_title", project: project.name)
        ).recordable
      end

      def status_for(row)
        value = row[:status].to_s.downcase
        return "accepted" if ACCEPTED.include?(value) || row[:accepted_at].present?
        return "sent" if SENT.include?(value) || row[:sent_at].present?
        "draft"
      end

      # Un taux legacy hors config du hub (ancienne grille) retombe sur 21 % :
      # le devis reste lisible, et le montant de repli reste celui d'origine.
      def vat_rate_for(row, project)
        rate = row[:vat_rate].to_d.round.to_i.to_s
        project.hub.vat_rate_options.include?(rate) ? rate : "21"
      end

      def cents(value)
        return nil if value.nil?
        (value.to_d * 100).round
      end
    end
  end
end
