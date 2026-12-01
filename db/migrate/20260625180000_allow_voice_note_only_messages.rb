# A voice note (#32) can be posted with no text body. Relax the NOT NULL guard on
# campfire_lines.body and ping_messages.body so a voice-note-only line/message
# persists; presence is still enforced at the model layer (body OR voice note OR,
# for pings, file attachments).
class AllowVoiceNoteOnlyMessages < ActiveRecord::Migration[8.1]
  def up
    change_column_null :campfire_lines, :body, true
    change_column_null :ping_messages, :body, true
  end

  def down
    change_column_null :campfire_lines, :body, false
    change_column_null :ping_messages, :body, false
  end
end
