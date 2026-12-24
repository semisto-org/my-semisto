# « Faire suivre »: the email an email carries to someone else.
class AddForwardsToMail < ActiveRecord::Migration[8.1]
  def change
    # Without a foreign key: an email whose original has gone must stop, not leave without it.
    add_reference :mail_deliveries, :forwards, index: true
    add_reference :mail_messages, :forwards, index: true, foreign_key: { to_table: :mail_messages, on_delete: :nullify }
  end
end
