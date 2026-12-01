# Semisto Experience (2026-10-07) — étape 2 : LES PROPOSITIONS des formateurs.
#
# • `experience_agreements` — la CONVENTION, versionnée : publier un nouveau
#   texte crée une version ; une proposition garde celle qu'elle a acceptée.
# • `experience_trainers` — un formateur invité (un Contact du hub) et le jeton
#   de SON lien personnel, par lequel il voit les dates ouvertes et propose.
# • `experience_proposals` — une proposition sur une date : contenu, jauge
#   (minimum obligatoire), prix, frais prévus, statut de facturation, accord
#   avec la convention. La coordination en retient une par date : c'est ce
#   choix qui crée la session (projet kind academy) et sa séance.
class CreateExperienceProposals < ActiveRecord::Migration[8.1]
  def change
    create_table :experience_agreements do |t|
      t.references :hub, null: false, foreign_key: true
      t.integer :version, null: false
      t.text :body, null: false
      t.references :published_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :experience_agreements, %i[hub_id version], unique: true

    create_table :experience_trainers do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :contact, null: false, foreign_key: true
      t.string :token, null: false
      t.references :invited_by, foreign_key: { to_table: :users }
      t.datetime :invitation_sent_at
      t.timestamps
    end
    add_index :experience_trainers, :token, unique: true
    add_index :experience_trainers, %i[hub_id contact_id], unique: true

    create_table :experience_proposals do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :experience_slot, null: false, foreign_key: true
      t.references :experience_trainer, null: false, foreign_key: true
      t.string :title, null: false
      t.text :summary, null: false, default: ""
      t.text :program, null: false, default: ""
      t.text :audience, null: false, default: ""
      t.text :what_to_bring, null: false, default: ""
      t.integer :min_participants, null: false
      t.integer :max_participants, null: false
      t.integer :price_cents, null: false
      t.jsonb :planned_costs, null: false, default: []
      t.string :billing_name, null: false, default: ""
      t.string :billing_number, null: false, default: ""
      t.boolean :show_email, null: false, default: false
      t.string :public_phone, null: false, default: ""
      t.references :experience_agreement, null: false, foreign_key: true
      t.datetime :agreement_accepted_at, null: false
      t.string :status, null: false, default: "submitted"
      t.references :project, foreign_key: true
      t.datetime :decided_at
      t.references :decided_by, foreign_key: { to_table: :users }
      t.timestamps
    end

    add_reference :experience_slots, :project, foreign_key: true
  end
end
