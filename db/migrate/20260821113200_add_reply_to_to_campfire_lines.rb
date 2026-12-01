class AddReplyToToCampfireLines < ActiveRecord::Migration[8.1]
  def change
    # #796 — répondre à une ligne précise du chat, comme on le fait déjà dans un
    # ping (`ping_messages.reply_to_id`). Même forme exactement : auto-référence
    # facultative, index sur la clé.
    #
    # `on_delete: :nullify` : supprimer une ligne « disparaît pour tout le
    # monde » (art. 1052), et les réponses qu'elle a suscitées, elles, restent.
    # Sans ce choix, ou bien la suppression échouait sur la contrainte, ou bien
    # elle emportait des messages qui n'appartiennent pas à leur auteur.
    add_reference :campfire_lines, :reply_to, null: true, index: true,
                  foreign_key: { to_table: :campfire_lines, on_delete: :nullify }
  end
end
