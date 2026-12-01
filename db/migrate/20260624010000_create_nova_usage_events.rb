class CreateNovaUsageEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :nova_usage_events do |t|
      t.references :hub, null: false, foreign_key: true
      # Source attribution (ISC-106): exactly one of project / ping_conversation.
      t.references :project, null: true, foreign_key: true
      t.references :ping_conversation, null: true, foreign_key: true
      # Triggering user (the human who addressed Nova — never Nova herself).
      t.references :user, null: true, foreign_key: true

      t.string :model, null: false
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :cache_creation_input_tokens, null: false, default: 0
      t.integer :cache_read_input_tokens, null: false, default: 0
      t.integer :turns, null: false, default: 0
      # Cost is derived from a per-model rate table at capture time (ISC-107),
      # stored in USD and converted to € at display via a configurable rate.
      t.decimal :cost_usd, null: false, default: 0, precision: 14, scale: 8

      t.timestamps
    end

    add_index :nova_usage_events, [ :hub_id, :created_at ]
  end
end
