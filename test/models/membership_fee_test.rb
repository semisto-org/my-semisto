require "test_helper"

# Epic #355 — Phase 1. Cotisation datée d'un membre : validations d'inclusion et
# cohérence des dates.
class MembershipFeeTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  setup do
    @hub = hubs(:wallonie)
    member = Member.create!(email: "cotisant@example.com", name: "Cotisant", locale: "fr")
    @enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.new(2026, 1, 1))
  end

  def build_fee(**overrides)
    MembershipFee.new({ hub: @hub, member_enrollment: @enrollment, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), amount_cents: 2000, source: "paid_online", status: "pending" }.merge(overrides))
  end

  test "une cotisation valide passe les validations" do
    assert build_fee.valid?
  end

  test "source et statut validés par inclusion" do
    assert_not build_fee(source: "cash_under_the_table").valid?
    assert_not build_fee(status: "maybe").valid?
  end

  test "ends_on antérieur à starts_on est refusé" do
    fee = build_fee(starts_on: Date.new(2026, 12, 31), ends_on: Date.new(2026, 1, 1))
    assert_not fee.valid?
    assert fee.errors[:ends_on].present?
  end

  test "scopes paid et pending" do
    paid = build_fee(status: "paid", paid_at: Time.current); paid.save!
    build_fee(status: "pending").save!
    assert_includes MembershipFee.paid, paid
    assert_equal 1, MembershipFee.pending.count
  end

  test "hub-scopé : exige un hub au niveau modèle" do
    fee = MembershipFee.new(member_enrollment: @enrollment, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), source: "paid_online", status: "pending")
    assert_not fee.valid?
    assert fee.errors[:hub].present?
  end
  # ── P3 — passage à paid : chemin unique, email de confirmation, idempotence ─
  test "mark_paid! pose paid/paid_at/source et envoie la confirmation" do
    fee = build_fee.tap(&:save!)
    assert_enqueued_emails 1 do
      assert fee.mark_paid!(on: Time.zone.local(2026, 7, 10, 12), source: "paid_manual")
    end
    fee.reload
    assert fee.paid?
    assert_equal Date.new(2026, 7, 10), fee.paid_at.to_date
    assert_equal "paid_manual", fee.source
  end

  test "mark_paid! est idempotent : déjà payée → false, pas d'email" do
    fee = build_fee(status: "paid", paid_at: Time.current).tap(&:save!)
    assert_no_enqueued_emails do
      assert_not fee.mark_paid!
    end
  end

  test "handle_payment_paid! (webhook) force la source paid_online" do
    fee = build_fee(source: "paid_manual").tap(&:save!)
    payment = Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "paid", paid_at: Time.current)
    fee.handle_payment_paid!(payment)
    assert_equal "paid_online", fee.reload.source
    assert_equal payment.paid_at.to_i, fee.paid_at.to_i
  end
end
