require "test_helper"

class VolunteeringScaleTest < ActiveSupport::TestCase
  test "2027 : les plafonds publiés par l'INAMI ; le majoré, pas encore publié, retombe sur l'ordinaire" do
    rate = VolunteeringScale.flat_rate(2027)
    assert_equal [ BigDecimal("45.80"), BigDecimal("1832.02") ], rate.values_at(:day, :an)
    assert_equal 1_832_02, VolunteeringScale.yearly_cap_cents(rate)
    assert_equal 1_832_02, VolunteeringScale.yearly_cap_cents(rate, special: true)
  end

  test "2026 : une catégorie spéciale a son plafond majoré" do
    assert_equal 3_233_91, VolunteeringScale.yearly_cap_cents(VolunteeringScale.flat_rate(2026), special: true)
  end

  test "une année hors barème refuse le forfait, sans inventer de plafond" do
    allowance = hubs(:wallonie).volunteer_allowances.build(volunteer_name: "Luc Exemple", on: Date.new(2099, 3, 1), days: 1, amount_cents: 10_00)
    assert_not allowance.valid?
    assert allowance.errors.of_kind?(:on, :bareme_unknown)
  end

  test "un forfait de 2027 s'enregistre au plafond du jour, pas au-delà" do
    build = ->(cents) { hubs(:wallonie).volunteer_allowances.build(volunteer_name: "Luc Exemple", on: Date.new(2027, 1, 4), days: 1, amount_cents: cents) }
    assert build.(45_80).valid?
    assert_not build.(45_81).valid?
  end
end
