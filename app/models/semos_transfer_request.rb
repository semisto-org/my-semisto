# One Semos transfer asked from the screen, under the Idempotency-Key the form
# sent (`POST /api/v1/my/semos/transfers`). A replay with the same key finds
# this row and answers with the same entry: a transfer is final (P33), it must
# never leave twice. See the migration for the lock.
class SemosTransferRequest < ApplicationRecord
  KEY_FORMAT = /\A[A-Za-z0-9_-]{16,100}\z/

  belongs_to :member
  belongs_to :semos_entry
  scope_regime :hub, via: :semos_entry # ISC-204, like the entry it points to

  validates :key, format: { with: KEY_FORMAT }

  # The request this member already made under this key, with what its answer needs.
  def self.previous(member, key) = includes(semos_entry: :credit_account).find_by(member: member, key: key)
end
