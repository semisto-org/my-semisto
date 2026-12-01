class AddHubToNotifications < ActiveRecord::Migration[8.1]
  def up
    # #797 — une notification savait à quel hub elle appartenait UNIQUEMENT par
    # jointure : `Notification.in_hub` passait par recording → bucket → hub. Une
    # notification sans recording — celle d'un boost de ping, qui vit hors spine —
    # était donc invisible dans la sidebar, et muette côté temps réel (#804 nomme
    # son flux par le hub).
    #
    # Le hub devient une colonne : la portée cesse d'être une déduction, la
    # jointure disparaît des lectures, et le hors-spine devient adressable.
    add_reference :notifications, :hub, null: true, index: true, foreign_key: true

    execute <<~SQL
      UPDATE notifications
         SET hub_id = projects.hub_id
        FROM recordings
        JOIN projects ON projects.id = recordings.bucket_id
       WHERE recordings.id = notifications.recording_id
    SQL
  end

  def down
    remove_reference :notifications, :hub
  end
end
