# Sérialisation API d'un mouvement du grand livre (Transaction). Montant signé en
# CENTS (négatif = sortie). Expose l'état de rapprochement — la surface API du
# rapprochement (mandat autonomie 2026-07-22).
class TransactionResource
  include Alba::Resource

  root_key :transaction, :transactions

  attributes :id, :date, :amount_cents, :currency, :counterpart, :memo, :category,
             :status, :source, :cash_account_id,
             :reconciled_document_type, :reconciled_document_id,
             :coda_import_id, :bank_ref,
             :created_at, :updated_at

  attribute :cash_account_name do |transaction|
    transaction.cash_account&.name
  end
end
