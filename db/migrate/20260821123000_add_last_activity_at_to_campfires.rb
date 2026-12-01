class AddLastActivityAtToCampfires < ActiveRecord::Migration[8.1]
  def up
    # #795 — « la salle se réveille » : un message qui arrive après une longue
    # silence pousse tout le projet, pas seulement les abonnés. Il faut donc
    # savoir DEPUIS QUAND le salon se tait, et le dériver à la lecture
    # (`MAX(created_at)` sur les lignes) coûterait une agrégation à chaque envoi.
    add_column :campfires, :last_activity_at, :datetime

    # Les salons existants héritent de la date de leur dernière ligne, sinon
    # tous se croiraient « endormis depuis toujours » et le premier message
    # posté après le déploiement réveillerait tout le monde d'un coup.
    execute <<~SQL
      UPDATE campfires
         SET last_activity_at = lignes.derniere
        FROM (SELECT campfire_id, MAX(created_at) AS derniere FROM campfire_lines GROUP BY campfire_id) AS lignes
       WHERE lignes.campfire_id = campfires.id
    SQL
  end

  def down
    remove_column :campfires, :last_activity_at
  end
end
