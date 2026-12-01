module Legacy
  module Administratio
    # Étape 8 — `expense_notes` (pré-jointes à leurs `expense_note_lines`) →
    # `Expense` (hub-scopé).
    #
    # La note de frais legacy est une demande de remboursement d'un contact
    # (numéro, objet, lignes chiffrées, total en CENTS). La cible n'a pas de
    # modèle « note de frais » : le mapping le plus fidèle est UNE Expense par
    # note — payment_type "reimbursement", montant = total exact de la note,
    # contact = demandeur — avec le numéro et le détail des lignes préservés en
    # notes (la cible n'a pas de lignes).
    #
    #   subject      → name          number → en notes (référence NF-…)
    #   note_date    → invoice_date  contact_id → supplier_contact (LegacyRef)
    #   total_cents  → amount_excl_vat_cents (déjà en cents — exacts) ; taux
    #                  "exempt" → TTC = HT = total legacy au centime
    #   status : draft → planned · to_send → processing · sent →
    #            ready_for_payment · paid → paid
    #   lines (position, label, unit_amount_cents × quantity = line_total_cents)
    #                → détail replié en notes, montants au centime préservés
    class ExpenseNoteImporter < BaseImporter
      STATUSES = {
        "draft"   => "planned",
        "to_send" => "processing",
        "sent"    => "ready_for_payment",
        "paid"    => "paid"
      }.freeze

      def legacy_table = "expense_notes"
      def target_class = Expense

      private

      def attributes(row)
        total = row[:total_cents].to_i
        {
          name: row[:subject].presence || "Note de frais #{row[:number]}",
          expense_type: "other",
          billing_zone: "belgium",
          status: STATUSES.fetch(row[:status].to_s, "planned"),
          payment_type: "reimbursement",
          vat_rate: "exempt",
          amount_excl_vat_cents: (total if total.nonzero?),
          invoice_date: row[:note_date],
          supplier_contact: resolve_contact(row, :contact_id),
          notes: composed_notes(row)
        }.compact
      end

      def create_only_attributes(_row) = { hub: hub }

      def composed_notes(row)
        parts = [ "Note de frais legacy #{row[:number]}".strip ]
        parts.concat(Array(row[:lines]).map(&:symbolize_keys).map do |line|
          "- #{line[:label]} : #{euros(line[:unit_amount_cents])} € × #{line[:quantity]} = #{euros(line[:line_total_cents])} €"
        end)
        parts << row[:notes].presence
        parts.compact.join("\n")
      end

      def euros(value_cents) = format("%.2f", value_cents.to_i / 100.0)
    end
  end
end
