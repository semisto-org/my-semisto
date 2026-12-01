# « Ne plus suivre ce fil » (Michael, 2026-10-28) : par personne et par racine
# de fil (une ligne de salon ou un message direct), le choix de ne plus être
# prévenu des réponses. Répondre à nouveau dans le fil efface la ligne, comme
# chez Slack.
class CreateThreadUnfollows < ActiveRecord::Migration[8.1]
  def change
    create_table :thread_unfollows do |t|
      t.references :user, null: false, foreign_key: true
      t.string :root_type, null: false
      t.bigint :root_id, null: false
      t.timestamps
    end
    add_index :thread_unfollows, %i[root_type root_id]
    add_index :thread_unfollows, %i[user_id root_type root_id], unique: true, name: "idx_thread_unfollows_unique"
  end
end
