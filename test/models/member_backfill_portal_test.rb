require "test_helper"

# Epic #355 (P6) — backfill de bascule du gate : chaque membre `portal_enabled`
# sans adhésion reçoit une adhésion adhérent offerte. PERSONNE ne perd l'accès.
class MemberBackfillPortalTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  test "un membre portal_enabled sans adhésion reçoit adhérent + cotisation offerte jusqu'à la fin de l'année" do
    orphan = Member.create!(email: "historique@example.com", name: "Membre Historique", locale: "fr",
      portal_enabled: true, portal_enabled_at: Time.zone.local(2026, 5, 1, 10))

    Member.backfill_enrollments_from_portal!(hub: @hub)

    enrollment = orphan.member_enrollments.sole
    assert_equal @hub, enrollment.hub
    assert_equal "adherent", enrollment.membership_type
    assert_equal Date.new(2026, 5, 1), enrollment.joined_on, "membre depuis = activation portail"
    fee = enrollment.membership_fees.sole
    assert_equal [ "offered_manual", "paid", 0, Date.current.end_of_year ],
      [ fee.source, fee.status, fee.amount_cents, fee.ends_on ]
    assert orphan.asbl_member?, "l'accès My Semisto est préservé par la bascule"
  end

  test "idempotent : rejouer ne crée aucun doublon" do
    Member.create!(email: "rejeu@example.com", name: "Re Jeu", locale: "fr", portal_enabled: true)
    Member.backfill_enrollments_from_portal!(hub: @hub)
    assert_no_difference -> { MemberEnrollment.count } do
      Member.backfill_enrollments_from_portal!(hub: @hub)
    end
  end

  test "un membre portal_enabled déjà enrollé n'est pas touché" do
    member = members(:one_member) # portal_enabled + adhésion fixture one_wallonie
    assert_no_difference -> { member.member_enrollments.count } do
      Member.backfill_enrollments_from_portal!(hub: @hub)
    end
  end

  test "un membre jamais activé ne reçoit rien" do
    off = Member.create!(email: "jamais@example.com", name: "Ja Mais", locale: "fr", portal_enabled: false)
    Member.backfill_enrollments_from_portal!(hub: @hub)
    assert_not off.asbl_member?
  end
end
