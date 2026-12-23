# A transfer waits a few seconds before it touches Gmail, the time to take it
# back (« Annuler »): `started_at` says that this time is over.
class AddStartedAtToMailTransfers < ActiveRecord::Migration[8.1]
  def change
    add_column :mail_transfers, :started_at, :datetime
  end
end
