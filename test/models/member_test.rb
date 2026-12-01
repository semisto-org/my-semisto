require "test_helper"

class MemberTest < ActiveSupport::TestCase
  # --- Member (identité globale) --------------------------------------------

  test "email is normalized (downcase) and unique" do
    Member.create!(email: "Foo@Example.com", locale: "fr")
    assert_equal "foo@example.com", Member.find_by(name: nil, email: "foo@example.com")&.email || Member.last.email
    dup = Member.new(email: "foo@example.com", locale: "fr")
    assert_not dup.valid?
  end

  test "locale is required" do
    assert_not Member.new(email: "x@example.com", locale: nil).valid?
  end

  # --- users.member_id par kind (ISC-208 / ISC-209) -------------------------

  test "a human user auto-provisions a member on creation (ISC-208)" do
    u = User.create!(email_address: "fresh@example.com", password: "s3cret-pass", full_name: "Fresh")
    assert u.member.present?
    assert_equal "fresh@example.com", u.member.email
  end

  test "an ai user (Nova) never has a member (ISC-209)" do
    nova = User.nova
    assert_equal "ai", nova.kind
    assert_nil nova.member_id
    nova.member = members(:one_member)
    assert_not nova.valid?, "un User IA ne peut pas porter de member_id"
  end

  # --- Promotion membre → utilisateur (ISC-208) -----------------------------

  test "promote_to_user! creates a linked human user without re-entry" do
    m = Member.create!(email: "prospect@example.com", name: "Prospect", locale: "fr")
    user = nil
    assert_no_difference -> { Member.count } do # réutilise le Member existant, n'en refabrique pas
      user = m.promote_to_user!(password: "s3cret-pass")
    end
    assert_equal m, user.member
    assert_equal "human", user.kind
    assert_equal "prospect@example.com", user.email_address
  end

  test "promote_to_user! refuses if the member already has a user" do
    assert_raises(RuntimeError) { members(:one_member).promote_to_user!(password: "s3cret-pass") }
  end

  # --- Backfill (migration) --------------------------------------------------

  test "backfill gives a member-less human user a Member + enrollment" do
    u = User.create!(email_address: "legacy@example.com", password: "s3cret-pass", full_name: "Legacy")
    Membership.create!(user: u, hub: hubs(:wallonie), role: "member")
    # Simule l'état pré-migration (humain sans Member) sans déclencher restrict/validation.
    # P6 : Membership.after_create a déjà enrôlé le Member → purger aussi l'adhésion,
    # sinon la FK member_enrollments → members bloque la suppression.
    member_id = u.member_id
    u.update_columns(member_id: nil)
    MemberEnrollment.where(member_id: member_id).destroy_all
    Member.where(id: member_id).delete_all

    assert_difference -> { Member.count } => 1, -> { MemberEnrollment.count } => 1 do
      Member.backfill_from_users!
    end
    assert_equal "legacy@example.com", u.reload.member.email
  end

  test "an invalid human user creates no orphan Member (rollback)" do
    assert_no_difference -> { Member.count } do
      User.create(email_address: "orphan@example.com") # pas de mot de passe → invalide
    end
    assert_nil Member.find_by(email: "orphan@example.com")
  end

  test "backfill is idempotent (replay creates nothing)" do
    assert_no_difference [ -> { Member.count }, -> { MemberEnrollment.count } ] do
      Member.backfill_from_users!
    end
  end

  # --- contacts.member_id (ISC-207) -----------------------------------------

  test "a member links to at most one contact per hub" do
    m = members(:one_member)
    Contact.create!(hub: hubs(:wallonie), kind: "person", member: m)
    dup = Contact.new(hub: hubs(:wallonie), kind: "person", member: m)
    assert_not dup.valid?
  end
end
