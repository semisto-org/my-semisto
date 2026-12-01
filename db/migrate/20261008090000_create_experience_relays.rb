# Semisto Experience (2026-10-08) — étape 4 : LA MESSAGERIE RELAIS entre un
# formateur et chacun de ses inscrits. Une adresse relais par inscription
# (experience-<jeton>@in.terranova.semisto.org) : l'inscrit y écrit, le
# formateur reçoit ; le formateur répond, l'inscrit reçoit. Aucun des deux ne
# voit l'adresse de l'autre. Les messages sont gardés : c'est le fil que le
# formateur retrouve dans My Semisto, et la trace en cas de litige.
class CreateExperienceRelays < ActiveRecord::Migration[8.1]
  def change
    create_table :experience_relays do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.references :participant, null: false, foreign_key: true
      t.string :token, null: false
      t.timestamps
    end
    add_index :experience_relays, :token, unique: true
    add_index :experience_relays, %i[project_id participant_id], unique: true

    create_table :experience_messages do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :experience_relay, null: false, foreign_key: true
      t.string :direction, null: false
      t.string :subject, null: false, default: ""
      t.text :body, null: false
      t.integer :attachments_count, null: false, default: 0
      t.timestamps
    end
  end
end
