# Fils de discussion dans la Messagerie (#1444) — lignes de salon et messages
# directs. Une réponse de fil pointe la RACINE du fil (`thread_parent`) ; elle
# vit dans le fil et, si « Envoyer aussi dans le canal » est coché (le défaut),
# aussi dans le flux principal. La racine porte son compteur et l'heure de la
# dernière réponse ; `thread_reads` retient, par personne, où elle en est.
class AddThreadsToChat < ActiveRecord::Migration[8.1]
  def change
    %i[campfire_lines ping_messages].each do |table|
      add_reference table, :thread_parent, foreign_key: { to_table: table, on_delete: :nullify }
      add_column table, :also_in_channel, :boolean, null: false, default: true
      add_column table, :thread_replies_count, :integer, null: false, default: 0
      add_column table, :last_thread_reply_at, :datetime
    end

    create_table :thread_reads do |t|
      t.references :user, null: false, foreign_key: true
      t.references :root, polymorphic: true, null: false
      t.datetime :read_at, null: false
      t.timestamps
    end
    add_index :thread_reads, %i[user_id root_type root_id], unique: true, name: "idx_thread_reads_unique"
  end
end
