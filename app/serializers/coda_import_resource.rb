# Priorité 7 — un import CODA, à l'API : le compte, la période et les soldes de
# l'extrait, le résultat, le contrôle de solde ; le détail (`detail: true`)
# ajoute les mouvements créés et reconnus.
class CodaImportResource
  include Alba::Resource
  root_key :coda_import, :coda_imports
  attributes :id, :cash_account_id, :filename, :account_iban, :old_balance_on, :old_balance_cents,
             :new_balance_on, :new_balance_cents, :created_count, :adopted_count, :skipped_count, :ignored_count,
             :undone_at, :created_at
  attribute(:imported_by) { |import| import.imported_by&.display_name }
  attribute(:ledger_balance_cents) { |import| import.undone? ? nil : import.ledger_balance_cents }
  attribute(:balance_gap_cents) { |import| import.undone? ? nil : import.balance_gap_cents }
  attribute(:transaction_ids) { |import| params[:detail] ? import.transactions.order(:date, :id).ids : nil }
  attribute(:adopted_transaction_ids) { |import| params[:detail] ? import.adopted_transaction_ids : nil }
end
