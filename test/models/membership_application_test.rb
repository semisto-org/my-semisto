require "test_helper"

# Adhésion en autonomie (2026-10-14) — la demande déposée sur /join/:hub ne
# devient une adhésion qu'au paiement confirmé, avec sa cotisation payée et
# l'e-mail de bienvenue ; le Payment est re-pointé sur la cotisation.
class MembershipApplicationTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    MembershipFeeRate.where(hub: @hub).delete_all
    @rate = @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2000, valid_from: Date.new(2026, 1, 1))
  end

  def submit(email: "jeanne@example.com", level: "graine", consent: "1")
    MembershipApplication.submit!(hub: @hub, name: "Jeanne Dupont", email: email, level: level, consent: consent)
  end

  test "les niveaux sont des multiples du barème adhérent" do
    assert_equal({ "graine" => 2000, "arbre" => 4000, "foret" => 8000 }, MembershipApplication.amounts_for(@rate))
  end

  test "le dépôt crée la demande et son paiement, mais AUCUNE adhésion" do
    application = nil
    assert_no_difference -> { MemberEnrollment.count } do
      assert_no_difference -> { Member.count } do
        application = submit(level: "arbre")
      end
    end
    assert_equal 4000, application.amount_cents
    payment = application.pending_payment
    assert_equal 4000, payment.amount_cents
    assert payment.payable?
    assert payment.membership?
    assert_equal "jeanne@example.com", payment.payer_email
    assert_match "Adhésion", payment.description
  end

  test "niveau inconnu → Graine ; consentement absent → refus" do
    assert_equal "graine", submit(level: "sequoia").level
    assert_raises(ActiveRecord::RecordInvalid) { submit(email: "autre@example.com", consent: "0") }
  end

  test "paiement confirmé → membre, adhésion, cotisation payée d'un an, e-mail de bienvenue" do
    application = submit
    payment = application.pending_payment

    assert_enqueued_email_with MembershipMailer, :welcome_paid, args: ->(args) { args.first.is_a?(MembershipFee) } do
      payment.mark_paid!(payment_intent_id: "pi_adhesion_1")
    end

    member = Member.find_by!(email: "jeanne@example.com")
    assert member.asbl_member?, "l'adhésion ouvre My Semisto"
    enrollment = member.member_enrollments.find_by!(hub: @hub)
    assert_equal "adherent", enrollment.membership_type
    fee = enrollment.membership_fees.sole
    assert_equal [ "paid_online", "paid", 2000 ], [ fee.source, fee.status, fee.amount_cents ]
    assert_equal fee.starts_on + 1.year - 1.day, fee.ends_on
    assert enrollment.in_good_standing?

    application.reload
    assert application.completed?
    assert_equal fee, application.membership_fee
    assert_equal fee, payment.reload.payable, "le paiement devient celui de la cotisation"
    revenue = Revenue.where(hub: @hub).order(:id).last
    assert_equal "Cotisations", revenue.category
  end

  test "rejouer le paiement n'ouvre ni seconde cotisation ni second e-mail" do
    application = submit
    payment = application.pending_payment
    payment.mark_paid!
    assert_no_difference -> { MembershipFee.count } do
      assert_no_enqueued_emails do
        application.reload.handle_payment_paid!(payment)
      end
    end
  end

  test "déjà membre : la cotisation prolonge la couverture, sans seconde adhésion" do
    enrollment = MemberEnrollment.enroll!(hub: @hub, email: "jeanne@example.com", name: "Jeanne", membership_type: "adherent")
    enrollment.membership_fees.create!(hub: @hub, source: "paid_online", status: "paid", amount_cents: 2000,
                                       starts_on: Date.current - 6.months, ends_on: Date.current + 6.months - 1.day)
    application = submit
    assert_no_difference -> { MemberEnrollment.count } do
      assert_enqueued_email_with MembershipMailer, :payment_confirmation, args: ->(args) { args.first.is_a?(MembershipFee) } do
        application.pending_payment.mark_paid!
      end
    end
    fee = application.reload.membership_fee
    assert_equal Date.current + 6.months, fee.starts_on
    assert_equal Date.current + 18.months - 1.day, enrollment.reload.paid_through
  end

  test "un contact du hub à la même adresse est rattaché au membre" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Jeanne", last_name: "Dupont", email: "Jeanne@Example.com")
    submit.pending_payment.mark_paid!
    assert_equal Member.find_by!(email: "jeanne@example.com").id, contact.reload.member_id
  end
end
