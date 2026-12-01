require "test_helper"

class UserTest < ActiveSupport::TestCase
  # #137 — mode « Toujours (24/7) » (quiet_hours_enabled=false) : jamais en heures
  # calmes, quelle que soit l'heure, donc le push n'est jamais différé.
  test "24/7 mode is never in quiet hours, even at 3am" do
    u = users(:one)
    u.update!(quiet_hours_enabled: false, timezone: "Brussels",
              quiet_hours_start: "22:00", quiet_hours_end: "07:00", quiet_hours_days: [ 1, 2, 3, 4, 5 ])
    three_am = Time.utc(2026, 7, 6, 1, 0) # 03:00 Brussels, un lundi
    assert_not u.in_quiet_hours?(three_am)
  end

  test "downcases and strips email_address" do
    user = User.new(email_address: " DOWNCASED@EXAMPLE.COM ")
    assert_equal("downcased@example.com", user.email_address)
  end

  # #76 — avatar attachment + validation.

  test "a valid image avatar attaches" do
    user = users(:one)
    user.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    assert user.valid?, user.errors.full_messages.to_sentence
    assert user.avatar.attached?
  end

  test "a non-image avatar is rejected without raising" do
    user = users(:one)
    user.avatar.attach(io: StringIO.new("not an image"), filename: "doc.txt", content_type: "text/plain", identify: false)
    assert_not user.valid?
    assert user.errors[:avatar].any?
  end

  test "an oversized avatar is rejected" do
    user = users(:one)
    big = "\x89PNG\r\n\x1a\n".dup + ("a" * (User::AVATAR_MAX_BYTES + 1))
    user.avatar.attach(io: StringIO.new(big), filename: "big.png", content_type: "image/png", identify: false)
    assert_not user.valid?
    assert user.errors[:avatar].any?
  end

  # #108 — Work Can Wait preferences.

  test "notifies_kind? is notify-by-default and honours the muted list" do
    user = users(:one)
    assert user.notifies_kind?("mention")
    user.update!(muted_notification_kinds: [ "mention" ])
    assert_not user.notifies_kind?("mention")
    assert user.notifies_kind?("comment")
  end

  test "notifies_kind? defers boost to its own opt-in column" do
    user = users(:one)
    user.update!(boost_notifications: false)
    assert_not user.notifies_kind?("boost")
    user.update!(boost_notifications: true)
    assert user.notifies_kind?("boost")
  end

  test "in_quiet_hours? is false when disabled" do
    user = users(:one)
    user.update!(quiet_hours_enabled: false)
    assert_not user.in_quiet_hours?(Time.utc(2026, 1, 1, 23, 0))
  end

  test "in_quiet_hours? handles an overnight window in the user timezone" do
    user = users(:one)
    user.update!(quiet_hours_enabled: true, timezone: "Brussels",
                 quiet_hours_start: "22:00", quiet_hours_end: "07:00")
    # 23:00 UTC == 00:00 Brussels (CET, winter) → inside the 22:00→07:00 window.
    assert user.in_quiet_hours?(Time.utc(2026, 1, 1, 23, 0))
    # 12:00 UTC == 13:00 Brussels → outside.
    assert_not user.in_quiet_hours?(Time.utc(2026, 1, 1, 12, 0))
  end

  # --- P.1 révisé Epic #355 P6 : staff ⇒ adhésion ASBL par hub d'accès --------

  test "créer un User humain avec une Membership enrôle son membre dans le hub" do
    u = User.create!(email_address: "staff@example.com", password: "s3cret-pass", full_name: "Staff")
    assert u.member.present?, "un humain est auto-provisionné d'un Member (ISC-208)"
    assert_not u.member.asbl_member?, "sans accès staff à un hub, pas encore d'adhésion"

    Membership.create!(user: u, hub: hubs(:wallonie), role: "member")
    assert u.member.reload.asbl_member?, "un accès staff à un hub implique l'adhésion ASBL (gate My Semisto)"
    assert u.member.member_enrollments.exists?(hub: hubs(:wallonie)), "l'adhésion est posée dans le hub de la Membership"
  end

  test "promote_to_user! sans Membership : membre présent, aucune adhésion (et c'est OK)" do
    m = Member.create!(email: "prospect2@example.com", name: "Prospect", locale: "fr")
    assert_not m.asbl_member?, "un simple membre démarre sans adhésion"
    user = m.promote_to_user!(password: "s3cret-pass")
    assert_equal m, user.member
    assert_not m.reload.asbl_member?, "devenir User sans accès staff n'ouvre pas d'adhésion"

    Membership.create!(user: user, hub: hubs(:wallonie), role: "member")
    assert m.reload.asbl_member?, "l'accès staff au hub ouvre l'adhésion (et donc My Semisto)"
  end

  test "un User IA (Nova) n'a pas de membre : aucun accès portail posé, aucune erreur" do
    nova = nil
    assert_nothing_raised { nova = User.nova }
    assert_nil nova.member_id, "une IA ne porte jamais de member (ISC-209)"
  end

  # « Vu en ligne » — présence throttlée (record_seen!).

  test "record_seen! écrit last_seen_at quand il est nil" do
    user = users(:one)
    assert_nil user.last_seen_at
    now = Time.current
    user.record_seen!(now)
    assert_in_delta now.to_f, user.reload.last_seen_at.to_f, 1
  end

  test "record_seen! est un no-op quand la dernière présence est fraîche (< 5 min)" do
    user = users(:one)
    stamp = 2.minutes.ago
    user.update_column(:last_seen_at, stamp)
    user.record_seen!(Time.current)
    assert_in_delta stamp.to_f, user.reload.last_seen_at.to_f, 1, "présence fraîche → aucune écriture"
  end

  test "record_seen! réécrit quand la dernière présence est périmée (> 5 min)" do
    user = users(:one)
    user.update_column(:last_seen_at, 10.minutes.ago)
    now = Time.current
    user.record_seen!(now)
    assert_in_delta now.to_f, user.reload.last_seen_at.to_f, 1
  end

  test "record_seen! ne touche pas updated_at (battement de cœur, pas un changement métier)" do
    user = users(:one)
    before = user.updated_at
    travel 10.minutes do
      user.record_seen!
    end
    assert_equal before.to_f, user.reload.updated_at.to_f, "un battement de présence ne doit pas bumper updated_at"
    assert_not_nil user.last_seen_at
  end

  # « En ligne » (2026-10-14) — la pastille verte des Messages directs.

  test "en_ligne? : vu il y a moins de EN_LIGNE, oui ; plus, ou jamais, non" do
    user = users(:one)
    assert_not user.en_ligne?, "jamais vu → hors ligne"
    user.update_column(:last_seen_at, 1.minute.ago)
    assert user.en_ligne?
    assert_includes User.en_ligne, user
    user.update_column(:last_seen_at, User::EN_LIGNE.ago - 1.second)
    assert_not user.en_ligne?
    assert_not_includes User.en_ligne, user
  end

  test "record_seen! avec le throttle du battement réécrit après une minute" do
    user = users(:one)
    user.update_column(:last_seen_at, 1.minute.ago)
    now = Time.current
    user.record_seen!(now, throttle: User::PRESENCE_THROTTLE)
    assert_in_delta now.to_f, user.reload.last_seen_at.to_f, 1
  end
end
