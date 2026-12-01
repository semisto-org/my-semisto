module Legacy
  module Administratio
    # Étape 8 — `bank_transactions` → `Transaction` (grand livre du hub).
    #
    # Colonnes legacy consommées :
    #   amount (signé, euros)   → amount_cents (cents exacts ; le signe EST le sens)
    #   date                    → date (date valeur — la référence legacy)
    #   counterpart_name        → counterpart
    #   remittance_info         → memo
    #   category                → category (vide partout au snapshot)
    #   currency                → currency (EUR partout)
    #   status                  → status VERBATIM (mêmes clés : unmatched/matched/ignored)
    #   bank_connection_id      → cash_account (FK REQUISE via LegacyRef — non
    #                             résolue → création différée + loggée, rejouable)
    #
    # source = "manual" : la cible n'a pas de source « synchro bancaire » (les
    # sources cash_expense/cash_revenue sont réservées aux mouvements de caisse
    # générés) ; « manual » garde la sémantique du scope to_reconcile.
    #
    # PERDU (documenté) : provider_transaction_id + internal_reference (IDs
    # externes M4 — aucun champ cible ; le mapping legacy→cible survit dans
    # LegacyRef, et la table legacy reste en archive-gel), booking_date (16
    # lignes ≠ date valeur au snapshot), counterpart_iban (1086 lignes).
    class TransactionImporter < BaseImporter
      def legacy_table = "bank_transactions"
      def target_class = Transaction

      private

      def attributes(row)
        {
          amount_cents: cents(row[:amount]),
          date: row[:date],
          counterpart: row[:counterpart_name].presence,
          memo: row[:remittance_info].presence,
          category: row[:category].presence,
          currency: row[:currency].presence,
          status: row[:status].presence
        }.compact
      end

      def create_only_attributes(_row) = { source: "manual" }

      # FK compte REQUISE : pas de compte résolu → différé (déjà loggé),
      # reconstruit au rejeu (le propre de l'étrangleur).
      def build_record(attrs, row)
        account = resolve!(row, fk_column: "bank_connection_id",
                                legacy_table: "bank_connections", legacy_id: row[:bank_connection_id])
        return nil if account.nil?
        Transaction.new(attrs.merge(cash_account: account))
      end
    end
  end
end
