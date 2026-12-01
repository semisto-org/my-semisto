# ISC-207/208/209 — identité Member globale (future base My Semisto/OTP/wallet)
# + adhésion par hub (MemberEnrollment = source canonique) + liens dérivés
# users.member_id (requis pour les humains, null pour les IA) et contacts.member_id.
class CreateMemberIdentity < ActiveRecord::Migration[8.1]
  def up
    create_table :members do |t|
      t.string :email, null: false
      t.string :name
      t.string :locale, null: false, default: "fr"
      t.timestamps
    end
    add_index :members, :email, unique: true

    create_table :member_enrollments do |t|
      t.references :member, null: false, foreign_key: true
      t.references :hub, null: false, foreign_key: true
      t.string :status, null: false, default: "active"
      t.date :joined_on
      t.date :left_on
      t.timestamps
    end
    add_index :member_enrollments, %i[member_id hub_id], unique: true, name: "index_member_enrollments_uniqueness"

    add_reference :users, :member, null: true, foreign_key: true
    add_reference :contacts, :member, null: true, foreign_key: true
    add_index :contacts, %i[hub_id member_id], unique: true, name: "index_contacts_on_hub_and_member"

    # Backfill idempotent : chaque User humain existant reçoit son Member (même
    # email/nom) + un enrollment par hub de Membership (DoD : aucun humain sans Member).
    Member.backfill_from_users!
  end

  def down
    remove_index :contacts, name: "index_contacts_on_hub_and_member"
    remove_reference :contacts, :member, foreign_key: true
    remove_reference :users, :member, foreign_key: true
    drop_table :member_enrollments
    drop_table :members
  end
end
