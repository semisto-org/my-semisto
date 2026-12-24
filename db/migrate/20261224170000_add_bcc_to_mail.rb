# Copie cachée (Michael, 2026-12-24: « parfois on utilise le bcc »): whoever is
# hidden from the others is kept from the draft to the email that has left, where
# only the team sees them.
class AddBccToMail < ActiveRecord::Migration[8.1]
  def change
    %i[mail_drafts mail_reviews mail_deliveries mail_messages].each do |table|
      add_column table, :bcc_people, :jsonb, null: false, default: []
    end
  end
end
