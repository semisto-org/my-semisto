# « Envoyer plus tard » (Michael, 2026-12-23, lot 4). `programmed` stays once the
# hour has come: its author is told if the email did not leave.
class AddProgrammedToMailDeliveries < ActiveRecord::Migration[8.1]
  def change
    add_column :mail_deliveries, :programmed, :boolean, default: false, null: false
    add_index :mail_deliveries, :send_at, where: "status = 'scheduled'", name: "index_mail_deliveries_on_scheduled"
  end
end
