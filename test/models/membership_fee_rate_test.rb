require "test_helper"

# Epic #355 — Phase 1. Barème de cotisation hub-scopé : résolution du tarif valide
# pour un type + une date.
class MembershipFeeRateTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other = hubs(:catalunya)
    @adherent = MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2027, 12, 31))
    @effectif = MembershipFeeRate.create!(hub: @hub, membership_type: "effectif", amount_cents: 6000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2027, 12, 31))
  end

  test "rate_for résout le tarif valide pour un type et une date" do
    assert_equal @adherent, MembershipFeeRate.rate_for(hub: @hub, membership_type: "adherent", on: Date.new(2026, 6, 1))
    assert_equal 6000, MembershipFeeRate.amount_for(hub: @hub, membership_type: "effectif", on: Date.new(2026, 6, 1))
  end

  test "rate_for ignore les périodes hors bornes et les autres hubs" do
    assert_nil MembershipFeeRate.rate_for(hub: @hub, membership_type: "adherent", on: Date.new(2025, 12, 31))
    assert_nil MembershipFeeRate.rate_for(hub: @hub, membership_type: "adherent", on: Date.new(2028, 1, 1))
    assert_nil MembershipFeeRate.rate_for(hub: @other, membership_type: "adherent", on: Date.new(2026, 6, 1))
  end

  test "rate_for prend la période la plus récente en cas de chevauchement" do
    newer = MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2500,
      valid_from: Date.new(2026, 7, 1), valid_until: nil)
    assert_equal newer, MembershipFeeRate.rate_for(hub: @hub, membership_type: "adherent", on: Date.new(2026, 8, 1))
  end

  test "valid_until antérieur à valid_from est refusé" do
    rate = MembershipFeeRate.new(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 6, 1), valid_until: Date.new(2026, 1, 1))
    assert_not rate.valid?
    assert rate.errors[:valid_until].present?
  end

  test "type d'adhésion validé par inclusion" do
    rate = MembershipFeeRate.new(hub: @hub, membership_type: "galaxie", amount_cents: 2000, valid_from: Date.new(2026, 1, 1))
    assert_not rate.valid?
    assert rate.errors[:membership_type].present?
  end
  # ── P2 — garde de suppression (une période commencée ne se supprime pas) ──
  test "une période déjà commencée refuse la suppression" do
    rate = MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.current - 1.month)
    assert_not rate.destroy
    assert rate.errors[:base].present?
    assert MembershipFeeRate.exists?(rate.id)
  end

  test "une période entièrement future se supprime" do
    rate = MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.current + 1.month)
    assert rate.destroy
    assert_not MembershipFeeRate.exists?(rate.id)
  end
end
