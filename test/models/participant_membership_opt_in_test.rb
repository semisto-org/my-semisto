require "test_helper"

# Epic #355 (P4) — invariant « adhésion via inscription Academy » : au 1er paiement
# confirmé d'un participant opt-in, adhésion adhérent offerte 1 € liée au participant
# + email de bienvenue. Couvre les 3 chemins par construction (callback Payment).
class ParticipantMembershipOptInTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Verte", email: "lea.verte@example.com")
    @participant = Participant.create!(contact: @contact, status: "registered", source: "form", membership_opt_in: true)
  end

  def enrollment
    Member.find_by(email: "lea.verte@example.com")&.member_enrollments&.find_by(hub: @hub)
  end

  test "1er paiement confirmé via mark_paid! → adhésion + cotisation 1 € + email" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "pending")
    assert_enqueued_emails 1 do
      payment.mark_paid!
    end

    e = enrollment
    assert e.present?, "l'adhésion est créée dans le hub du contact"
    assert_equal "adherent", e.membership_type
    assert_equal payment.paid_at.to_date, e.joined_on

    fee = e.membership_fees.sole
    assert_equal [ "offered_activity", "paid", 100 ], [ fee.source, fee.status, fee.amount_cents ]
    assert_equal @participant.id, fee.participant_id, "cotisation liée au participant"
    assert_equal payment.paid_at.to_date, fee.starts_on
    assert_equal payment.paid_at.to_date + 1.year - 1.day, fee.ends_on

    member = e.member
    assert member.asbl_member?, "My Semisto annoncé par l'email = accès réel (gate = adhésion)"
    assert_equal member.id, @contact.reload.member_id, "lien CRM posé"
  end

  test "paiement encodé directement paid (chemin admin, sans mark_paid!) déclenche aussi" do
    assert_enqueued_emails 1 do
      @participant.payments.create!(amount_cents: 5000, status: "paid", paid_at: Time.current)
    end
    assert enrollment.present?, "le callback couvre les créations déjà-paid"
  end

  test "2e paiement (solde) : aucune seconde adhésion, aucun email" do
    @participant.payments.create!(amount_cents: 3000, status: "paid", paid_at: Time.current)
    assert_no_difference -> { MemberEnrollment.count } do
      assert_no_enqueued_emails do
        @participant.payments.create!(amount_cents: 9000, status: "pending").mark_paid!
      end
    end
  end

  test "déjà membre du hub : aucune cotisation créée" do
    member = Member.for_email!(@contact.email, name: @contact.display_name)
    MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.new(2025, 1, 1))
    assert_no_difference -> { MembershipFee.count } do
      assert_no_enqueued_emails do
        @participant.payments.create!(amount_cents: 12000, status: "pending").mark_paid!
      end
    end
  end

  test "opt-out : rien ne se passe" do
    optout = Participant.create!(contact: @hub.contacts.create!(kind: "person", first_name: "Non", last_name: "Merci", email: "non@example.com"),
      status: "registered", source: "form", membership_opt_in: false)
    assert_no_difference -> { MemberEnrollment.count } do
      assert_no_enqueued_emails do
        optout.payments.create!(amount_cents: 12000, status: "pending").mark_paid!
      end
    end
  end

  test "contact sans email : no-op propre" do
    without_email = Participant.create!(contact: @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Email"),
      status: "registered", source: "manual", membership_opt_in: true)
    assert_no_difference -> { MemberEnrollment.count } do
      without_email.payments.create!(amount_cents: 1000, status: "pending").mark_paid!
    end
  end

  test "le rejeu du webhook (mark_paid! déjà paid) ne redéclenche rien" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "pending")
    payment.mark_paid!
    assert_no_difference -> { MembershipFee.count } do
      assert_no_enqueued_emails do
        assert_not payment.mark_paid!
      end
    end
  end
end
