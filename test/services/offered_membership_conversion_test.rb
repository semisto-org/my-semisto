require "test_helper"

# #413 — campagne de conversion des adhésions OFFERTES : email de valeur d'abord,
# invitation volontaire au moins 7 jours après, jamais de double envoi, jamais
# rien pour une couverture réellement payée.
class OfferedMembershipConversionTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2028, 12, 31))
    @offered = enroll("offerte@example.com", source: "offered_manual")
    @paid = enroll("payee@example.com", source: "paid_online")
    @on = Date.new(2026, 10, 15)
  end

  def enroll(email, source:)
    member = Member.create!(email: email, name: email.split("@").first.capitalize, locale: "fr")
    enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.new(2026, 1, 1))
    enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: source.start_with?("offered") ? 0 : 2000, source: source, status: "paid", paid_at: Time.current)
    enrollment
  end

  def campaign(on = @on) = OfferedMembershipConversion.new(@hub, on: on)

  test "la cible : couverture offerte seulement, jamais une couverture payée" do
    targets = campaign.targets
    assert_includes targets, @offered
    assert_not_includes targets, @paid
  end

  test "email de valeur : un envoi par adhésion offerte, sans cotisation ni lien de paiement" do
    assert_no_difference -> { MembershipFee.count } do
      assert_enqueued_emails 1 do
        assert_equal 1, campaign.send_value_emails!
      end
    end
    assert_not_nil @offered.reload.conversion_value_sent_at
    assert_nil @paid.reload.conversion_value_sent_at
  end

  test "email de valeur rejoué : aucun double envoi" do
    campaign.send_value_emails!
    assert_no_enqueued_emails { assert_equal 0, campaign.send_value_emails! }
  end

  test "invitation : rien avant l'email de valeur" do
    assert_no_difference -> { MembershipFee.count } do
      assert_equal 0, campaign.send_invitations!
    end
  end

  test "invitation : rien tant que le délai de 7 jours court" do
    @offered.update_column(:conversion_value_sent_at, @on.in_time_zone - 3.days)
    assert_equal [ @offered ], campaign.invitation_waiting
    assert_no_difference -> { MembershipFee.count } do
      assert_equal 0, campaign.send_invitations!
    end
  end

  test "invitation après le délai : cotisation 2027 contiguë + Payment + email, une seule fois" do
    @offered.update_column(:conversion_value_sent_at, @on.in_time_zone - 8.days)
    assert_enqueued_emails 1 do
      assert_equal 1, campaign.send_invitations!
    end
    fee = @offered.membership_fees.pending.sole
    assert_equal Date.new(2027, 1, 1), fee.starts_on
    assert_equal Date.new(2027, 12, 31), fee.ends_on
    assert_equal 2000, fee.amount_cents
    assert fee.payments.sole.pay_token.present?
    assert_not_nil fee.requested_at
    assert_not_nil @offered.reload.conversion_invited_at

    assert_no_difference -> { MembershipFee.count } do
      assert_no_enqueued_emails { assert_equal 0, campaign.send_invitations! }
    end
  end

  test "invitation sans barème pour 2027 : personne n'est invité sans montant" do
    MembershipFeeRate.delete_all
    @offered.update_column(:conversion_value_sent_at, @on.in_time_zone - 8.days)
    assert_no_enqueued_emails { assert_equal 0, campaign.send_invitations! }
    assert_nil @offered.reload.conversion_invited_at
  end

  test "un membre offert qui a déjà une cotisation en attente sort de la cible" do
    @offered.membership_fees.create!(hub: @hub, starts_on: Date.new(2027, 1, 1), ends_on: Date.new(2027, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending")
    assert_not_includes campaign.targets, @offered
  end

  test "le renouvellement quotidien ignore toujours l'adhésion offerte invitée" do
    @offered.update_column(:conversion_value_sent_at, @on.in_time_zone - 8.days)
    campaign.send_invitations!
    assert_no_difference -> { @offered.membership_fees.count } do
      MembershipRenewalsJob.perform_now(on: Date.new(2026, 10, 31))
    end
  end
end
