module Legacy
  module Administratio
    # Étape 8 — `bank_reconciliations` → lien `Transaction#reconciled_document`
    # (+ status "matched").
    #
    # Le rapprochement legacy ne crée AUCUN enregistrement cible : il matérialise
    # le lien 1:1 mouvement ↔ pièce (Expense/Revenue) que la cible porte sur la
    # Transaction. La « cible » du LegacyRef est donc le mouvement déjà importé
    # (fusion via match_existing — `created` reste 0 par construction ; les liens
    # réellement posés se lisent au compteur #links_set).
    #
    # NON REPRÉSENTABLE (skippé + journalisé, jamais silencieux) : un mouvement
    # ventilé sur PLUSIEURS pièces (1 mouvement / 3 pièces au snapshot
    # 2026-07-06) — la cible ne porte qu'une pièce par mouvement ; poser une des
    # trois serait une écriture comptable fausse. Les montants partiels
    # (bank_reconciliations.amount) et confidence/matched_by/notes n'ont pas de
    # champ cible : perdus (documentés) — le statut « matched » du mouvement,
    # lui, arrive déjà verbatim via TransactionImporter.
    #
    # DIFFÉRÉ + LOGGÉ (rejouable, healing) : mouvement ou pièce pas encore
    # importés → LegacyUnresolvedRef, aucun LegacyRef posé, réparé au rejeu.
    class ReconciliationImporter < BaseImporter
      RECONCILABLE_TABLES = { "Expense" => "expenses", "Revenue" => "revenues" }.freeze

      attr_reader :links_set

      def initialize(hub:)
        @links_set = 0
        super(hub: hub)
      end

      def legacy_table = "bank_reconciliations"
      def target_class = Transaction

      # Pré-filtre : ventilations multi-pièces et types inattendus sont skippés
      # AVANT le flux de base (comptés dans report.skipped/errors).
      def run(rows)
        rows = Array(rows).map(&:symbolize_keys)
        rows = reject_unknown_types(rows)
        rows = reject_splits(rows)
        super(rows)
      end

      private

      def attributes(_row) = {}

      # Fusion : la cible est le mouvement importé — à condition que la PIÈCE
      # soit résoluble aussi (sinon différé, aucun LegacyRef, rejouable).
      def match_existing(row)
        transaction = resolve!(row, fk_column: "bank_transaction_id",
                                    legacy_table: "bank_transactions", legacy_id: row[:bank_transaction_id])
        return nil if transaction.nil?
        return nil if resolve_document(row).nil?
        transaction
      end

      def build_record(_attrs, _row) = nil # jamais de création — différé jusqu'à résolution

      # Pose le lien (idempotent : déjà posé → no-op). Appelé aussi au rejeu.
      def after_import_row(transaction, row, _ref)
        document = resolve_document(row)
        return if document.nil? || transaction.reconciled_document == document
        unless transaction.reconciled_document.nil? # jamais d'écrasement (prod vivante fait foi)
          Rails.logger.warn("[Legacy::Administratio] bank_reconciliations##{row[:id]} — mouvement déjà rapproché d'une AUTRE pièce côté cible, lien legacy non posé")
          return
        end
        transaction.update!(reconciled_document: document, status: "matched")
        @links_set += 1
      end

      def resolve_document(row)
        table = RECONCILABLE_TABLES.fetch(row[:reconcilable_type].to_s)
        resolve!(row, fk_column: "reconcilable_id", legacy_table: table, legacy_id: row[:reconcilable_id])
      end

      def reject_unknown_types(rows)
        rows.reject do |row|
          next false if RECONCILABLE_TABLES.key?(row[:reconcilable_type].to_s)
          skip!(row, "reconcilable_type inattendu : #{row[:reconcilable_type].inspect}")
          true
        end
      end

      def reject_splits(rows)
        split_ids = rows.group_by { |r| r[:bank_transaction_id] }
                        .select { |_, group| group.size > 1 }.keys
        rows.reject do |row|
          next false unless split_ids.include?(row[:bank_transaction_id])
          skip!(row, "ventilation multi-pièces (mouvement legacy ##{row[:bank_transaction_id]}) — 1 pièce par mouvement côté cible, lien non posé")
          true
        end
      end

      def skip!(row, message)
        report.skipped += 1
        report.errors << { id: row[:id], error: message }
        Rails.logger.warn("[Legacy::Administratio] SKIP bank_reconciliations##{row[:id]} — #{message}")
      end
    end
  end
end
