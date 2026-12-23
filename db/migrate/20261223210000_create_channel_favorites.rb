# Les favoris de la Messagerie (Michael, 2026-12-23 : « je veux pouvoir
# ajouter certains canaux ou échanges directs en favoris, pour y accéder plus
# facilement »). Un favori se pose sur UN canal (`Campfire`) ou UNE
# conversation de messages directs (`PingConversation`), pour une personne,
# comme la sourdine (`channel_mutes`).
#
# Jusqu'ici, la section « Favoris » montrait les salons des projets étoilés
# (`project_memberships.starred`). Pour que personne ne perde ses favoris, la
# migration les reprend : chaque salon d'un projet étoilé (hors QG, que la
# section n'a jamais montré) devient un favori. Ensuite, les deux vivent
# séparément : étoiler un projet ne touche plus la Messagerie.
class CreateChannelFavorites < ActiveRecord::Migration[8.1]
  def up
    create_table :channel_favorites do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :channel_type, null: false
      t.bigint :channel_id, null: false
      t.timestamps
    end
    add_index :channel_favorites, %i[user_id channel_type channel_id], unique: true, name: "idx_channel_favorites_unique"
    add_index :channel_favorites, %i[channel_type channel_id], name: "index_channel_favorites_on_channel"

    execute <<~SQL
      INSERT INTO channel_favorites (user_id, channel_type, channel_id, created_at, updated_at)
      SELECT DISTINCT pm.user_id, 'Campfire', r.recordable_id, NOW(), NOW()
      FROM project_memberships pm
      JOIN projects p ON p.id = pm.project_id
      JOIN recordings r ON r.bucket_id = p.id AND r.recordable_type = 'Campfire'
      WHERE pm.starred = TRUE AND COALESCE(p.kind, '') <> 'hq'
      ON CONFLICT DO NOTHING
    SQL
  end

  def down
    drop_table :channel_favorites
  end
end
