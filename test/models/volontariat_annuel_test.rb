require "test_helper"

# Audit comptable (priorité 8) — le barème légal des volontaires et la liste
# nominative annuelle : une ligne par personne, tarif au-dessus du plafond,
# plus de 2 000 km, notes refusées ou d'une autre année laissées dehors.
class VolontariatAnnuelTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
  end

  def claim!(km:, rate:, paid_on:, status: "paid", user: @user, **extra)
    claim = @hub.mileage_claims.create!(user: user, kilometers: km, rate_cents: rate, period: "x", **extra)
    claim.update_columns(status: status, paid_on: paid_on)
    claim
  end

  test "le barème : plafond voiture daté, forfaits de l'année, hors barème = nil" do
    assert_equal BigDecimal("0.4761"), BaremeVolontariat.km_voiture(Date.new(2026, 10, 24))
    assert_equal BigDecimal("0.4449"), BaremeVolontariat.km_voiture(Date.new(2026, 3, 1))
    assert_nil BaremeVolontariat.km_voiture(Date.new(2020, 1, 1))
    assert_equal BigDecimal("1760.83"), BaremeVolontariat.forfait(2026)[:an]
    assert_equal false, BaremeVolontariat.tarif_au_dessus?(47, Date.new(2026, 10, 24))
    assert_equal true, BaremeVolontariat.tarif_au_dessus?(45, Date.new(2026, 3, 1))
    assert_nil BaremeVolontariat.tarif_au_dessus?(99, Date.new(2020, 1, 1))
  end

  test "une ligne par personne, avec ses contrôles" do
    claim!(km: 1_500, rate: 47, paid_on: Date.new(2026, 9, 1))
    claim!(km: 600, rate: 45, paid_on: Date.new(2026, 3, 1)) # 0,45 > 0,4449 à cette date
    claim!(km: 100, rate: 42, paid_on: Date.new(2026, 4, 1), user: nil, external_requester_name: "Anne Exemple")
    claim!(km: 900, rate: 42, paid_on: Date.new(2026, 5, 1), status: "rejected")
    claim!(km: 900, rate: 42, paid_on: Date.new(2025, 5, 1))

    list = VolontariatAnnuel.new(@hub, 2026)
    assert_equal [ "Anne Exemple", @user.full_name ].sort_by(&:downcase), list.rows.map(&:name)
    mine = list.rows.find { |r| r.name == @user.full_name }
    assert_equal 2_100, mine.kilometers
    assert mine.over_rate?
    assert mine.over_km?
    anne = list.rows.find { |r| r.name == "Anne Exemple" }
    assert_not anne.over_rate?
    assert_not anne.over_km?
    assert_equal 1_500 * 47 + 600 * 45 + 100 * 42, list.total_cents

    csv = list.to_csv
    assert_includes csv.lines.first, "nom;email;date;regime"
    assert_includes csv, "2026-03-01"
    assert_equal 4, csv.lines.size
  end

  test "un forfait : dans le barème il passe avec sa dépense, au-delà il est refusé" do
    a = @hub.volunteer_allowances.create!(user: @user, on: Date.new(2026, 5, 2), days: 2, amount_cents: 88_04, purpose: "Chantier")
    assert_equal "ready_for_payment", a.expense.status
    assert_equal 88_04, a.expense.total_incl_vat_cents
    assert_equal VolunteerAllowance::EXPENSE_CATEGORY, a.expense.category

    over_day = @hub.volunteer_allowances.new(user: @user, on: Date.new(2026, 5, 3), days: 1, amount_cents: 50_00)
    assert_not over_day.valid?
    assert over_day.errors.of_kind?(:amount_cents, :over_day)

    # 88,04 + 38 × 44,02 = 1 760,80 € : à 3 centimes du plafond annuel.
    38.times { |i| @hub.volunteer_allowances.create!(user: @user, on: Date.new(2026, 6, 1) + i, days: 1, amount_cents: 44_02) }
    assert_equal 1_760_80, @hub.volunteer_allowances.in_year(2026).sum(:amount_cents)
    over_year = @hub.volunteer_allowances.new(user: @user, on: Date.new(2026, 8, 1), days: 1, amount_cents: 44_02)
    assert_not over_year.valid?
    assert over_year.errors.of_kind?(:amount_cents, :over_year)
    over_year.special_category = true
    assert over_year.valid?

    assert_not @hub.volunteer_allowances.new(user: @user, on: Date.new(2020, 1, 1), amount_cents: 10_00).valid?
  end

  test "un forfait après plus de 2 000 km de frais réels est refusé ; la liste signale le cumul" do
    claim!(km: 2_100, rate: 47, paid_on: Date.new(2026, 9, 1))
    refused = @hub.volunteer_allowances.new(user: @user, on: Date.new(2026, 9, 2), amount_cents: 20_00)
    assert_not refused.valid?
    assert refused.errors.of_kind?(:base, :over_km)

    other = users(:two)
    @hub.volunteer_allowances.create!(user: other, on: Date.new(2026, 3, 2), amount_cents: 20_00)
    claim!(km: 2_500, rate: 47, paid_on: Date.new(2026, 9, 1), user: other)
    row = VolontariatAnnuel.new(@hub, 2026).rows.find { |r| r.name == other.full_name }
    assert row.cumul_violation?
    assert_equal 20_00, row.forfait_cents
  end

  test "retirer un forfait retire sa dépense ; payé, il reste" do
    a = @hub.volunteer_allowances.create!(volunteer_name: "Anne Exemple", on: Date.new(2026, 5, 2), amount_cents: 30_00)
    expense_id = a.expense_id
    a.destroy!
    assert_not Expense.exists?(expense_id)

    b = @hub.volunteer_allowances.create!(volunteer_name: "Anne Exemple", on: Date.new(2026, 5, 3), amount_cents: 30_00)
    b.expense.update!(status: "paid", payment_date: Date.new(2026, 5, 4))
    assert_not b.destroy
    assert VolunteerAllowance.exists?(b.id)
  end
end
