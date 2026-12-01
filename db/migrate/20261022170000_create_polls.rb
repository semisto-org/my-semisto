# Academy (2026-10-22) — LES SONDAGES. Un sondage de DATES (oui / peut-être /
# non sur chaque créneau, comme Doodle) ou de RÉPONSES LIBRES (plusieurs
# questions). N'importe qui répond par un lien ouvert, en donnant son nom ; un
# membre connecté est reconnu, et ceux que la coordination invite voient un
# rappel dans My Semisto tant qu'ils n'ont pas répondu.
class CreatePolls < ActiveRecord::Migration[8.1]
  def change
    create_table :polls do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :title, null: false
      t.text :description, null: false, default: ""
      t.string :token, null: false
      t.string :status, null: false, default: "open"
      t.date :closes_on
      t.datetime :closed_at
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :polls, :token, unique: true
    add_check_constraint :polls, "kind IN ('dates', 'questions')", name: "polls_kind_check"
    add_check_constraint :polls, "status IN ('open', 'closed')", name: "polls_status_check"

    # Un créneau (sondage de dates) ou une question (réponses libres).
    create_table :poll_items do |t|
      t.references :poll, null: false, foreign_key: true
      t.integer :position, null: false, default: 0
      t.date :date
      t.string :start_time, null: false, default: ""
      t.string :end_time, null: false, default: ""
      t.string :label, null: false, default: ""
      t.timestamps
    end

    # Les membres que la coordination invite : eux voient le rappel.
    create_table :poll_invitations do |t|
      t.references :poll, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.timestamps
    end
    add_index :poll_invitations, [ :poll_id, :member_id ], unique: true

    # Une réponse : un nom, et le membre quand il était connecté. `edit_token`
    # laisse la personne sans compte revenir corriger depuis son navigateur.
    create_table :poll_responses do |t|
      t.references :poll, null: false, foreign_key: true
      t.references :member, foreign_key: true
      t.string :name, null: false
      t.string :edit_token, null: false
      t.timestamps
    end
    add_index :poll_responses, :edit_token, unique: true
    add_index :poll_responses, [ :poll_id, :member_id ], unique: true, where: "member_id IS NOT NULL"

    create_table :poll_answers do |t|
      t.references :poll_response, null: false, foreign_key: true
      t.references :poll_item, null: false, foreign_key: true
      t.string :choice
      t.text :text, null: false, default: ""
      t.timestamps
    end
    add_index :poll_answers, [ :poll_response_id, :poll_item_id ], unique: true
    add_check_constraint :poll_answers, "choice IS NULL OR choice IN ('yes', 'maybe', 'no')", name: "poll_answers_choice_check"
  end
end
