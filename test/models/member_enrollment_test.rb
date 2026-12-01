require "test_helper"

# Epic #355 — Phase 1. Type d'adhésion + journal + agrégats de cotisation portés par
# l'enrollment (source canonique de l'appartenance à un hub).
class MemberEnrollmentTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "nouveau@example.com", name: "Nouveau", locale: "fr")
  end

  test "type par défaut adhérent et validé par inclusion" do
    enrollment = MemberEnrollment.new(member: @member, hub: @hub, status: "active", membership_type: "galaxie")
    assert_not enrollment.valid?
    assert enrollment.errors[:membership_type].present?
  end

  test "la création journalise le type initial à la date d'adhésion" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active",
      membership_type: "adherent", joined_on: Date.new(2026, 3, 1))
    assert_equal 1, enrollment.membership_type_changes.count
    change = enrollment.membership_type_changes.first
    assert_equal "adherent", change.membership_type
    assert_equal Date.new(2026, 3, 1), change.effective_on
  end

  test "change_type! met à jour le type et journalise la transition datée" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active",
      membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
    enrollment.change_type!("effectif", effective_on: Date.new(2026, 6, 15))

    assert_equal "effectif", enrollment.reload.membership_type
    assert_equal 2, enrollment.membership_type_changes.count
  end

  test "membership_type_on reconstruit le type à une date depuis le journal" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active",
      membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
    enrollment.change_type!("effectif", effective_on: Date.new(2026, 6, 15))

    assert_nil enrollment.membership_type_on(Date.new(2026, 1, 1)), "avant l'adhésion : aucun type"
    assert_equal "adherent", enrollment.membership_type_on(Date.new(2026, 3, 1))
    assert_equal "effectif", enrollment.membership_type_on(Date.new(2026, 6, 15))
    assert_equal "effectif", enrollment.membership_type_on(Date.new(2026, 12, 31))
  end

  test "paid_through et in_good_standing? déduits des cotisations payées" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.new(2026, 1, 1))
    assert_nil enrollment.paid_through
    assert_not enrollment.in_good_standing?

    enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    # Une cotisation encore en attente n'entre pas dans le calcul.
    enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2027, 1, 1), ends_on: Date.new(2027, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending")

    assert_equal Date.new(2026, 12, 31), enrollment.reload.paid_through
    assert enrollment.in_good_standing?(Date.new(2026, 6, 1))
    assert_not enrollment.in_good_standing?(Date.new(2027, 6, 1)), "période payée échue"
  end

  # ── P2 — statut de cotisation dérivé (affiché dans Administratio) ─────────
  test "fee_status : aucune, payée, offerte, échue" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.new(2026, 1, 1))
    assert_equal :none, enrollment.fee_status(Date.new(2026, 6, 1))

    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    assert_equal :current, enrollment.reload.fee_status(Date.new(2026, 6, 1))
    assert_equal :overdue, enrollment.fee_status(Date.new(2027, 6, 1)), "couverture échue"

    fee.update!(source: "offered_manual", amount_cents: 0)
    assert_equal :offered, enrollment.reload.fee_status(Date.new(2026, 6, 1))
  end

  test "fee_status : une cotisation seulement pending est À RÉGLER (pas échue)" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.new(2026, 1, 1))
    enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending")
    assert_equal :pending, enrollment.fee_status(Date.new(2026, 6, 1))
  end

  test "fee_status : une couverture payée expirée (sans pending) est Échue" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.new(2025, 1, 1))
    enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    assert_equal :overdue, enrollment.fee_status(Date.new(2026, 6, 1))
  end

  test "effectif_since : début du bloc contigu effectif, nil pour un adhérent" do
    enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active",
      membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
    assert_nil enrollment.effectif_since

    enrollment.change_type!("effectif", effective_on: Date.new(2026, 6, 15))
    assert_equal Date.new(2026, 6, 15), enrollment.reload.effectif_since

    # Aller-retour : redevient adhérent puis effectif — le « depuis » repart du dernier bloc.
    enrollment.change_type!("adherent", effective_on: Date.new(2027, 1, 1))
    assert_nil enrollment.reload.effectif_since
    enrollment.change_type!("effectif", effective_on: Date.new(2027, 5, 1))
    assert_equal Date.new(2027, 5, 1), enrollment.reload.effectif_since
  end
end
