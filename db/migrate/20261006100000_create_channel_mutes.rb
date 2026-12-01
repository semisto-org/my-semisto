# Messagerie (#1447) — mettre un CANAL en sourdine : un salon Chat ou une
# conversation de ping. Rien à voir avec `mutes` (ISC-44), qui fait taire une
# PERSONNE partout. Une ligne par personne et par canal.
class CreateChannelMutes < ActiveRecord::Migration[8.1]
  def change
    create_table :channel_mutes do |t|
      t.references :user, null: false, foreign_key: true
      t.references :channel, polymorphic: true, null: false
      t.timestamps
    end
    add_index :channel_mutes, %i[user_id channel_type channel_id], unique: true, name: "idx_channel_mutes_unique"
  end
end
