class AddMessageBoardRecordingToDrafts < ActiveRecord::Migration[8.1]
  # #787 — le pendant de `vault_recording_id` pour les messages : un brouillon de
  # message doit se souvenir du tableau où il partira. Sans lui, une publication
  # différée n'a pas de destination, et le job ne pouvait que désarmer.
  def change
    add_reference :drafts, :message_board_recording, foreign_key: { to_table: :recordings }
  end
end
