# Les catégories de message board deviennent un RÉFÉRENTIEL, comme chez Basecamp
# (relevé le 2026-08-01 : « 📢 Announcement · ✨ FYI · ❤️ Heartbeat · 💡 Pitch ·
# 👋 Question », plus « Edit categories… »).
#
# Chez nous c'était une chaîne libre retapée à chaque message : « Annonce » et
# « annonces » faisaient deux catégories, aucune ne pouvait être renommée ni
# supprimée, et rien ne portait d'emoji. Un référentiel se range ; une chaîne
# libre se salit.
#
# La colonne `messages.category` est CONSERVÉE et reste remplie : rien ne se
# perd, et toute lecture qui l'utilisait encore continue de marcher.
class CreateMessageCategories < ActiveRecord::Migration[8.1]
  def up
    create_table :message_categories do |t|
      t.references :bucket, null: false, foreign_key: { to_table: :projects }
      t.string :name, null: false
      t.string :emoji
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :message_categories, [ :bucket_id, :name ], unique: true
    add_reference :messages, :message_category, foreign_key: true, index: true

    # Reprise des valeurs libres existantes : une catégorie par (projet, valeur),
    # dans l'ordre d'apparition. Aucun message ne perd son étiquette.
    reprise = select_all(<<~SQL).to_a
      SELECT r.bucket_id, m.category, MIN(m.created_at) AS premiere
      FROM messages m
      JOIN recordings r ON r.recordable_id = m.id AND r.recordable_type = 'Message'
      WHERE m.category IS NOT NULL AND m.category <> ''
      GROUP BY r.bucket_id, m.category
      ORDER BY r.bucket_id, premiere
    SQL

    position = Hash.new(0)
    reprise.each do |row|
      bucket_id = row["bucket_id"]
      nom = row["category"]
      execute(<<~SQL)
        INSERT INTO message_categories (bucket_id, name, position, created_at, updated_at)
        VALUES (#{bucket_id}, #{connection.quote(nom)}, #{position[bucket_id]}, NOW(), NOW())
        ON CONFLICT (bucket_id, name) DO NOTHING
      SQL
      position[bucket_id] += 1
    end

    execute(<<~SQL)
      UPDATE messages
      SET message_category_id = mc.id
      FROM recordings r, message_categories mc
      WHERE r.recordable_id = messages.id
        AND r.recordable_type = 'Message'
        AND mc.bucket_id = r.bucket_id
        AND mc.name = messages.category
    SQL
  end

  def down
    remove_reference :messages, :message_category, foreign_key: true
    drop_table :message_categories
  end
end
