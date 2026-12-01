require "test_helper"

# Le calcul du prix d'une activité Academy (2026-11-04). Les chiffres de
# l'exemple donné à Michael : 2 jours d'animation à 300 €, un lieu à 150 €,
# 120 km à 0,47 €, 15 € de repas et 5 € de matériel par personne, 12 places,
# 30 % de marge, TVA 21 % → 150 € TVAC, seuil à 8 inscrit·es.
class PriceEstimateTest < ActiveSupport::TestCase
  def exemple(extra_lines = [], **opts)
    PriceEstimate.from({
      "participants" => opts.fetch(:participants, 12), "margin_percent" => opts.fetch(:margin, 30),
      "lines" => [
        { "kind" => "trainer", "per" => "session", "quantity" => "2", "unit_euros" => "300" },
        { "kind" => "venue", "per" => "session", "quantity" => "1", "unit_euros" => "150" },
        { "kind" => "mileage", "per" => "session", "quantity" => "120", "unit_euros" => "0,47" },
        { "kind" => "meals", "per" => "participant", "quantity" => "1", "unit_euros" => "15" },
        { "kind" => "material", "per" => "participant", "quantity" => "1", "unit_euros" => "5" }
      ] + extra_lines
    }, vat_rate: 21)
  end

  test "l'exemple : prix conseillé, seuil, bénéfice" do
    e = exemple
    assert_equal 80_640, e.fixed_cents
    assert_equal 2_000, e.variable_cents
    assert_equal 8_720, e.cost_per_participant_cents
    assert_equal 12_457, e.exact_price_excl_vat_cents
    assert_equal 15_000, e.price_incl_vat_cents, "150,73 € TVAC s'arrondit à 150 €"
    assert_equal 12_397, e.price_excl_vat_cents
    assert_equal 8, e.break_even_participants
    assert_equal 12 * (12_397 - 2_000) - 80_640, e.net_cents
  end

  test "une nuit d'hébergement à 35 € par personne : 210 € TVAC, seuil à 7" do
    e = exemple([ { "kind" => "lodging", "per" => "participant", "quantity" => "1", "unit_euros" => "35" } ])
    assert_equal 5_500, e.variable_cents
    assert_equal 21_000, e.price_incl_vat_cents
    assert_equal 7, e.break_even_participants, "806,40 € ÷ (173,55 € − 55 €), arrondi au-dessus"
  end

  test "coût total : fixes + coûts par participant·e × participant·es visé·es" do
    assert_equal 80_640 + 2_000 * 12, exemple.total_cost_cents
    assert_equal 80_640 + 2_000 * 20, exemple(participants: 20).total_cost_cents
    assert_nil exemple(participants: nil).total_cost_cents
    assert_equal exemple.total_cost_cents, exemple.as_json["total_cost_cents"]
  end

  test "le seuil se lit au prix conseillé, qui baisse quand on vise plus d'inscrit·es (2026-11-11)" do
    small, large = exemple(participants: 12), exemple(participants: 20)
    assert_operator large.price_excl_vat_cents, :<, small.price_excl_vat_cents
    assert_operator large.break_even_participants, :>, small.break_even_participants
    assert_equal (large.fixed_cents.to_d / (large.price_excl_vat_cents - large.variable_cents)).ceil, large.break_even_participants
  end

  test "le prix pratiqué garde le prix conseillé et déplace le seuil (2026-11-11)" do
    base = exemple(participants: 12)
    practiced = PriceEstimate.from(base.to_h.merge("practiced_price_euros" => "180"), vat_rate: 21)
    assert_equal 15_000, practiced.price_incl_vat_cents, "le prix conseillé ne bouge pas"
    assert_equal 18_000, practiced.selected_price_incl_vat_cents
    assert_equal 14_876, practiced.selected_price_excl_vat_cents
    assert_equal (80_640.to_d / (14_876 - 2_000)).ceil, practiced.break_even_participants
    assert_operator practiced.break_even_participants, :<, base.break_even_participants
    assert_equal 12 * (14_876 - 2_000) - 80_640, practiced.net_cents
    assert_equal 18_000, PriceEstimate.from(practiced.to_h, vat_rate: 21).practiced_price_incl_vat_cents, "se stocke et se relit"
    assert_nil PriceEstimate.from(base.to_h.merge("practiced_price_euros" => ""), vat_rate: 21).practiced_price_incl_vat_cents
    assert_not base.to_h.key?("practiced_price_incl_vat_cents"), "sans prix pratiqué, rien de plus ne se stocke"
  end

  test "sans participant·es visé·es ni coûts, pas de prix" do
    assert_nil exemple(participants: nil).price_incl_vat_cents
    assert_nil PriceEstimate.from({ "participants" => 10, "lines" => [] }).price_incl_vat_cents
  end

  test "un prix qui ne couvre pas les coûts d'une place : jamais rentable" do
    e = PriceEstimate.from({ "participants" => 10, "margin_percent" => 0,
                             "lines" => [ { "kind" => "meals", "per" => "participant", "unit_euros" => "1" } ] }, vat_rate: 21)
    assert_equal 500, e.price_incl_vat_cents, "jamais 0 € quand il y a des coûts"
    assert_equal 0, e.break_even_participants, "aucun coût fixe : rentable dès la première inscription"
  end

  test "ce qui se stocke se relit à l'identique" do
    e = exemple
    again = PriceEstimate.from(e.to_h, vat_rate: 21)
    assert_equal e.to_h, again.to_h
    assert_equal e.price_incl_vat_cents, again.price_incl_vat_cents
    assert_equal "Animation", e.lines.first.label, "une ligne sans libellé prend celui de son genre"
  end

  test "une ligne libre sans libellé est ignorée ; la marge est bornée" do
    e = PriceEstimate.from({ "margin_percent" => "120", "lines" => { "0" => { "kind" => "other", "label" => " ", "unit_euros" => "10" } } })
    assert_empty e.lines
    assert_equal 95, e.margin_percent
  end

  test "une session prend le modèle de son type, les nuits reprises des séances" do
    hub = hubs(:wallonie)
    user = users(:one)
    type = hub.training_types.create!(name: "Stage modèle")
    type.save_cost_model!(exemple([ { "kind" => "lodging", "per" => "participant", "quantity" => "1", "unit_euros" => "35" } ]).to_h)
    project = Project.create!(hub: hub, name: "Stage de mars", kind: "academy", creator: user, training_type: type, vat_rate: 0)
    calendar = project.schedule_root!(creator: user)
    [ Date.new(2027, 3, 5), Date.new(2027, 3, 6), Date.new(2027, 3, 7) ].each do |d|
      Recording.compose!(bucket: project, creator: user, parent: calendar,
                         recordable: ScheduleEntry.new(starts_at: d.in_time_zone.change(hour: 9), ends_at: d.in_time_zone.change(hour: 17)), title: "Séance")
    end

    e = project.price_estimate_view
    assert_equal "type", e.source
    assert_equal 21, e.vat_rate, "une session à 0 % prend les 21 % de l'Academy"
    assert_equal 2, e.lines.find { |l| l.kind == "lodging" }.quantity, "trois jours d'affilée = deux nuits"
    assert project.reload.price_estimate.blank?, "rien n'est enregistré à la lecture"

    project.apply_price_estimate!(creator: user)
    project.reload
    assert_equal "session", project.price_estimate_view.source
    assert_equal project.price_estimate_view.price_incl_vat_cents, project.base_tariff.price_cents
    assert_equal 21, project.vat_rate
  end
end
