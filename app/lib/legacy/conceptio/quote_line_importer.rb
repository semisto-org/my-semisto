module Legacy
  module Conceptio
    # 7b.4-V1.x T3 (ISC-520) — `design_quote_lines` → `QuoteLine`, enfant de
    # spine de son devis. Dès qu'un devis retrouve UNE ligne, ses totaux se
    # recalculent des lignes et le repli legacy s'efface : la ligne fait foi.
    class QuoteLineImporter < BaseImporter
      def legacy_table = "design_quote_lines"
      def target_class = QuoteLine

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        quote = resolve!(row, fk_column: "quote_id", legacy_table: "design_quotes", legacy_id: row[:quote_id])
        return nil unless quote
        return nil if row[:description].blank?

        recording = quote.recording
        position = recording.children.active.where(recordable_type: "QuoteLine").count
        Recording.compose!(
          bucket: recording.bucket, creator: creator, parent: recording,
          recordable: QuoteLine.new(
            description: row[:description],
            quantity: row[:quantity].presence || 1,
            unit: row[:unit].presence,
            unit_price_cents: cents(row[:unit_price]),
            position: position,
            **timestamp_attributes(row)
          ),
          title: row[:description]
        ).recordable
      end

      def cents(value) = value.nil? ? 0 : (value.to_d * 100).round
    end
  end
end
