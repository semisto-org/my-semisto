class CreateQuestionParticipants < ActiveRecord::Migration[8.1]
  def change
    # 1051 §3.2 — « Select participants (who gets asked) » : la sélection
    # EXPLICITE des interrogés, posée à la création et modifiable à l'édition.
    # Une question SANS ligne interroge tout le projet (défaut historique —
    # les questions d'avant la sélection continuent d'interroger tout le
    # monde, nouveaux membres compris). Même patron que CheckinOptout : la FK
    # pointe le RECORDING de la question.
    create_table :question_participants do |t|
      t.references :question_recording, null: false, foreign_key: { to_table: :recordings }
      t.references :user, null: false, foreign_key: true
      t.timestamps
    end
    add_index :question_participants, [ :question_recording_id, :user_id ], unique: true
  end
end
