# Une ligne de mouvement (Transaction) pour les tableaux d'Administratif : le
# grand livre (`/administratio/transactions`, A5) et la Caisse (A7) la
# dessinent pareil, sans appel par ligne. Elle dit le compte, l'origine, le
# sens, la pièce rapprochée, et ce qui s'y modifie encore (`edit_fields`) :
#
# - un mouvement venu de la banque, né d'une pièce payée en espèces ou
#   rapproché d'une pièce garde sa date, son compte et son montant (`frozen`) ;
# - dans un exercice clôturé, seuls les champs libres du modèle bougent
#   (`fiscal_locked`, `Transaction::FISCAL_FREE_ATTRIBUTES`) ;
# - rapproché, né d'une pièce ou dans un exercice clôturé, il ne se supprime pas.
class Administratio::TransactionRow
  # Les cellules du tableau v1 (`Administratio::TransactionsController#inline_fields`).
  FIELDS = %w[date cash_account_id counterpart memo category credit debit].freeze
  # Celles qu'un mouvement figé garde (v1 `FROZEN_FIELDS`).
  FROZEN_FIELDS = %w[date cash_account_id credit debit].freeze

  # Les exercices clôturés du hub, par structure : { structure_id => [plages] }.
  def self.clotures(hub)
    hub.fiscal_years.closed.pluck(:structure_id, :starts_on, :ends_on)
       .group_by(&:first).transform_values { |l| l.map { |_, du, to| du..to } }
  end

  # « cash_piece » : né d'une pièce payée en espèces ; « bank » : venu d'un
  # extrait ; « reconciled » : ses montant et date sont ceux que la pièce a
  # soldés, on défait le rapprochement avant de les changer.
  def self.frozen_state(tx)
    if tx.cash_generated? then "cash_piece"
    elsif tx.bank_ref.present? then "bank"
    elsif tx.reconciled? then "reconciled"
    end
  end

  def self.verrouille?(tx, closings)
    closings.fetch(tx.cash_account&.structure_id, []).any? { |r| r.cover?(tx.date) }
  end

  def self.as_json(tx, closings)
    frozen = frozen_state(tx)
    locked = verrouille?(tx, closings)
    doc = tx.reconciled_document
    cells = FIELDS.reject { |c| frozen && FROZEN_FIELDS.include?(c) }
    cells &= Transaction::FISCAL_FREE_ATTRIBUTES if locked
    TransactionResource.new(tx).to_h.merge(
      direction: tx.direction,
      source_kind: tx.cash_generated? ? "cash" : (tx.bank_ref.present? ? "bank" : "manual"),
      cash_account: tx.cash_account && { id: tx.cash_account.id, name: tx.cash_account.name, kind: tx.cash_account.kind },
      reconciled_document: doc && { type: tx.reconciled_document_type, id: doc.id, name: doc.try(:name), url: record_link(doc) },
      frozen: frozen, fiscal_locked: locked,
      edit_fields: cells,
      deletable: !tx.reconciled? && !tx.cash_generated? && !locked
    )
  end

  # Le lien de la pièce rapprochée, même cible que la v1.
  def self.record_link(doc)
    Administratio::ReactLinks.reconciled_record(doc)
  end
end
