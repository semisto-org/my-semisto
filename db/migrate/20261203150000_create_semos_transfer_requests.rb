# A Semos transfer is immediate and final (P33), so a request must never pay
# twice. The screen sends one Idempotency-Key per filled form; the first request
# with that key writes the entry and this row, in one transaction. A replay (a
# double tap, a retry after a lost answer) finds the row and gets the first
# result back, without writing anything. The unique index is the lock: a
# concurrent replay waits for the first transaction, then finds its row.
class CreateSemosTransferRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :semos_transfer_requests do |t|
      t.references :member, null: false, foreign_key: true, index: false
      t.string :key, null: false
      t.references :semos_entry, null: false, foreign_key: true, index: { unique: true }
      t.datetime :created_at, null: false
    end
    add_index :semos_transfer_requests, %i[member_id key], unique: true
  end
end
