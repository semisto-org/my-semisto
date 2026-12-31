require "test_helper"

# Academy (2026-10-07) — un code promo : ses trois façons de réduire, ses
# contrôles (activité, dates, plafond) et sa normalisation.
class PromoCodeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @focus = Project.create!(hub: @hub, name: "Focus sur ton jardin-forêt", kind: "academy", creator: @user)
    @other_one = Project.create!(hub: @hub, name: "Taille fruitière", kind: "academy", creator: @user)
  end

  def promo(**attrs)
    @hub.promo_codes.create!({ code: "focus790", discount_kind: "price", amount_cents: 79_000,
                               activity_ids: [ @focus.id ] }.merge(attrs))
  end

  test "prix cible : 980 € → 790 €, et une cible au-dessus du prix ne réduit rien" do
    code = promo
    assert_equal "FOCUS790", code.code, "stocké en majuscules"
    assert_equal 19_000, code.discount_for(98_000)
    assert_equal 0, code.discount_for(50_000)
  end

  test "pourcentage et montant retiré, jamais plus que le prix" do
    assert_equal 24_500, promo(code: "P25", discount_kind: "percent", percent_off: 25, amount_cents: nil).discount_for(98_000)
    amount = promo(code: "M100", discount_kind: "amount", amount_cents: 10_000)
    assert_equal 10_000, amount.discount_for(98_000)
    assert_equal 5_000, amount.discount_for(5_000)
  end

  test "le code se retrouve sans casse ni espaces, et reste unique dans le hub" do
    promo
    assert_equal "FOCUS790", PromoCode.lookup(@hub, " focus 790 ").code
    dup = @hub.promo_codes.new(code: "Focus790", discount_kind: "percent", percent_off: 10)
    assert_not dup.valid?
    assert dup.errors.added?(:code, :taken)
  end

  test "check! refuse hors activité, hors dates, désactivé ou épuisé" do
    code = promo(max_uses: 1)
    assert_equal code, code.check!(@focus)
    assert_equal :not_for_activity, assert_raises(PromoCode::Refused) { code.check!(@other_one) }.reason

    code.update!(starts_on: Date.current + 1)
    assert_equal :not_started, assert_raises(PromoCode::Refused) { code.check!(@focus) }.reason
    code.update!(starts_on: nil, ends_on: Date.current - 1)
    assert_equal :expired, assert_raises(PromoCode::Refused) { code.check!(@focus) }.reason
    code.update!(ends_on: nil, active: false)
    assert_equal :inactive, assert_raises(PromoCode::Refused) { code.check!(@focus) }.reason
    code.update!(active: true)

    list = @focus.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.people.create!(first_name: "Ana", last_name: "Lopez")
    rec = Recording.compose!(bucket: @focus, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", promo_code: code, discount_cents: 19_000))
    assert_equal :exhausted, assert_raises(PromoCode::Refused) { code.check!(@focus) }.reason

    # Une annulation rend son utilisation.
    rec.recordable.update!(status: "cancelled")
    assert_equal code, code.check!(@focus)
  end

  test "une activité d'un autre hub ne s'active pas" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", creator: @user)
    code = @hub.promo_codes.new(code: "X", discount_kind: "percent", percent_off: 10, activity_ids: [ elsewhere.id ])
    assert_not code.valid?
    assert code.errors.key?(:activity_ids)
  end

  test "le dû d'une inscription retire la réduction figée" do
    list = @focus.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    cat = Recording.compose!(bucket: @focus, creator: @user, parent: list,
      recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 98_000)).recordable
    contact = @hub.contacts.people.create!(first_name: "Ana", last_name: "Lopez")
    pa = Recording.compose!(bucket: @focus, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, participant_category: cat, status: "registered",
                                  promo_code: promo, discount_cents: 19_000)).recordable

    assert_equal 98_000, pa.gross_expected_cents
    assert_equal 79_000, pa.expected_cents
    assert_equal 79_000, Academio::ExpectedRevenue.new(@hub, [ @focus.id ]).by_activity[@focus.id]
    assert_equal 19_000, Academio::ActivityFinancialReport.for(@focus).discounts_cents
  end
end
