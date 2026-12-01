# Academio (emails automatiques) — journal d'envoi : garantit qu'un email du cycle de
# vie n'est envoyé qu'UNE fois (par participant, par type d'email, et par séance pour
# les emails liés à une session). Idempotence assurée en code via find_or_create_by.
class CreateAcademyEmailDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :academy_email_deliveries do |t|
      t.references :participant, null: false, foreign_key: true
      t.references :schedule_entry, null: true, foreign_key: true # séance (rappel/feedback)
      t.string :kind, null: false # confirmation | reminder | balance | feedback
      t.datetime :sent_at, null: false
      t.timestamps
    end
    add_index :academy_email_deliveries, [ :participant_id, :kind, :schedule_entry_id ], name: "index_academy_email_deliveries_dedupe"
  end
end
