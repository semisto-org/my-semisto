require "test_helper"

# Epic #355 (P3) — job quotidien de renouvellement des cotisations : fenêtre de
# 2 mois, idempotence stricte (la pending est le marqueur), période contiguë ou
# repartant du jour, jamais de cotisation sans barème.
class MembershipRenewalsJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    # Barème couvrant large pour les tests (les seeds ne sont pas chargés en test).
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2028, 12, 31))
    @member = Member.create!(email: "renouvelle@example.com", name: "Rémi Nouvelle", locale: "fr")
    @enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.new(2026, 1, 1))
  end

  def cover_until(date)
    @enrollment.membership_fees.create!(hub: @hub, starts_on: date - 1.year + 1.day, ends_on: date,
      amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
  end

  test "expiration dans la fenêtre → cotisation pending contiguë + Payment + email" do
    cover_until(Date.new(2026, 8, 31)) # expire dans ~1,5 mois
    assert_difference -> { @enrollment.membership_fees.pending.count }, 1 do
      assert_enqueued_emails 1 do
        MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16))
      end
    end
    fee = @enrollment.membership_fees.pending.sole
    assert_equal Date.new(2026, 9, 1), fee.starts_on, "période contiguë à la couverture"
    assert_equal Date.new(2027, 8, 31), fee.ends_on
    assert_equal 2000, fee.amount_cents
    payment = fee.payments.sole
    assert_equal "pending", payment.status
    assert_equal 2000, payment.amount_cents
    assert payment.pay_token.present?, "le lien /pay/:token existe"
  end

  test "couverture échue → la nouvelle période repart du jour" do
    cover_until(Date.new(2026, 5, 31)) # déjà expiré
    MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16))
    fee = @enrollment.membership_fees.pending.sole
    assert_equal Date.new(2026, 7, 16), fee.starts_on
    assert_equal Date.new(2027, 7, 15), fee.ends_on
  end

  test "rejouer le job : aucune double cotisation, aucun double email" do
    cover_until(Date.new(2026, 8, 31))
    MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16))
    assert_no_difference -> { @enrollment.membership_fees.count } do
      assert_no_enqueued_emails do
        MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16))
      end
    end
  end

  test "couverture encore longue → rien" do
    cover_until(Date.new(2026, 12, 31)) # expire dans > 2 mois
    assert_no_difference -> { @enrollment.membership_fees.count } do
      assert_no_enqueued_emails { MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16)) }
    end
  end

  test "jamais cotisé (paid_through nil) → rien (c'est le rôle de la campagne)" do
    assert_no_difference -> { @enrollment.membership_fees.count } do
      MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16))
    end
  end

  test "pas de barème pour la nouvelle période → skip, pas de cotisation sans montant" do
    MembershipFeeRate.delete_all
    cover_until(Date.new(2026, 8, 31))
    assert_no_difference -> { @enrollment.membership_fees.count } do
      assert_no_enqueued_emails { MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16)) }
    end
  end

  # ── Garde-fou #413 : une adhésion OFFERTE ne se facture pas toute seule ─────
  # Le backfill P6 a couvert 176 personnes jusqu'à fin 2026 sans qu'elles aient
  # jamais entendu parler de cotisation. Les convertir est une campagne à écrire,
  # pas un effet de bord du job quotidien.
  def offered_until(date, source: "offered_manual")
    @enrollment.membership_fees.create!(hub: @hub, starts_on: date - 1.year + 1.day, ends_on: date,
      amount_cents: 0, source: source, status: "paid", paid_at: Time.current)
  end

  test "adhésion OFFERTE expirant dans la fenêtre → aucune cotisation, aucun email" do
    offered_until(Date.new(2026, 8, 31))
    assert_no_difference -> { @enrollment.membership_fees.count } do
      assert_no_enqueued_emails { MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16)) }
    end
  end

  test "adhésion offerte via une inscription Academy → même traitement" do
    offered_until(Date.new(2026, 8, 31), source: "offered_activity")
    assert_no_difference -> { @enrollment.membership_fees.count } do
      assert_no_enqueued_emails { MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16)) }
    end
  end

  test "couverture MIXTE (offerte + payée à la même échéance) → renouvellement normal" do
    # Le membre a bien réglé quelque chose : il n'est pas dans le lot des 176.
    offered_until(Date.new(2026, 8, 31))
    cover_until(Date.new(2026, 8, 31))
    assert_difference -> { @enrollment.membership_fees.pending.count }, 1 do
      assert_enqueued_emails 1 do
        MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16))
      end
    end
  end

  test "a payé 2025 mais 2026 lui est OFFERT → pas de relance automatique" do
    cover_until(Date.new(2025, 12, 31))       # ancienne cotisation réglée
    offered_until(Date.new(2026, 8, 31))      # la couverture COURANTE est un cadeau
    assert_no_difference -> { @enrollment.membership_fees.count } do
      assert_no_enqueued_emails { MembershipRenewalsJob.perform_now(on: Date.new(2026, 7, 16)) }
    end
  end

  test "coverage_paid? distingue la couverture réglée de la couverture offerte" do
    assert_not @enrollment.coverage_paid?, "aucune couverture → pas payée"
    offered_until(Date.new(2026, 8, 31))
    assert_not @enrollment.reload.coverage_paid?, "couverture offerte → pas payée"
    cover_until(Date.new(2026, 8, 31))
    assert @enrollment.reload.coverage_paid?, "couverture mixte → payée"
  end
end
