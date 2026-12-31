require "test_helper"

# v2 (C8): the members' space in hub settings, in React. Semos outlets and
# vouchers read through `/my/hub/settings/semos-outlets` (amounts formatted by
# `Semos.amount`, as v1) and write through the existing API, which now also
# takes typed amounts (`price`, `promo_amount`) read by `Semos.cents_from_text`.
# The marketplace settings get their API (`/hub_settings/marketplace`). Every
# object stays bound to the hub: another hub's is a 404, never a write.
class ApiMyHubSettingsMemberSpaceTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/settings".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 1)
    @plant = @hub.semos_outlets.create!(pole: @nursery, title: "Godet", price_cents: 150, member_yearly_cap: 30, pole_wide_cap: true)
    @day = @hub.semos_outlets.create!(pole: @academy, title: "Journée de module", price_cents: 100_000, stock: 3, active: false)
    @member = members(:one_member)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def json = JSON.parse(response.body)

  def open_semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
  end

  test "a member who is not admin: 403 on each read and each write" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    %w[semos-outlets marketplace].each do |screen|
      get "#{BASE}/#{screen}"
      assert_response :forbidden, screen
    end
    patch "/api/v1/hub_settings/marketplace", params: { monthly_reward_cap: 9 }, headers: SAME_ORIGIN, as: :json
    assert_response :forbidden
    assert_equal 5, MarketplaceReward.monthly_cap(@hub.reload)
  end

  test "the navigation and the dashboard tiles lead to the v2 screens" do
    get "#{BASE}/semos-outlets"
    entries = json["hub_settings_semos_outlets"]["navigation"].flat_map { |g| g["entries"] }.to_h { |e| [ e["key"], e["url"] ] }
    assert_equal "/app/hub/settings/semos-outlets", entries["debouches"]
    assert_equal "/app/hub/settings/marketplace", entries["marketplace"]

    get "/hub_settings?ancienne=1"
    assert_select "a[data-testid=hub-settings-semos-outlets-link][href='/app/hub/settings/semos-outlets']"
    assert_select "a[data-testid=hub-settings-marketplace-link][href='/app/hub/settings/marketplace']"
  end

  test "Semos outlets: the catalogue by pole, labels as v1, never another hub's outlet" do
    elsewhere_pole = @other_hub.poles.create!(label: "Ailleurs")
    elsewhere = @other_hub.semos_outlets.create!(pole: elsewhere_pole, title: "Ailleurs", price_cents: 100)
    get "#{BASE}/semos-outlets"
    assert_response :success
    s = json["hub_settings_semos_outlets"]
    assert_equal false, s["open"]
    assert_equal [ "Pépinière-école", "Academy" ], s["catalogue"].map { _1["pole"]["label"] }
    plant = s["catalogue"][0]["outlets"][0]
    assert_equal "1,5 Semos", plant["price_label"]
    assert_equal "1,5", plant["price_text"]
    assert_equal "30 par membre et par an, communs au pôle", plant["cap_label"]
    assert_equal "Stock libre", plant["stock_label"]
    assert_equal [ "on_sale", "En vente" ], plant.values_at("sale", "sale_label")
    day = s["catalogue"][1]["outlets"][0]
    assert_equal "1\u202F000 Semos", day["price_label"], "the narrow no-break space of Semos.amount"
    assert_equal "1000", day["price_text"], "the typed form has no thousands separator, so it reads back"
    assert_equal Semos.cents_from_text(day["price_text"]), 100_000
    assert_equal [ "off_sale", "Retiré de la vente" ], day.values_at("sale", "sale_label")
    assert_equal "3 en stock", day["stock_label"]
    ids = s["catalogue"].flat_map { |g| g["outlets"].map { _1["id"] } }
    assert_not_includes ids, elsewhere.id
    assert_not_includes s["poles"].map { _1["id"] }, elsewhere_pole.id
  end

  test "Semos outlets: pending vouchers carry the amount and the cancel question; closed ones their date" do
    open_semos!
    voucher = Semos::Purchase.buy!(member: @member, outlet: @plant, quantity: 2)
    done = Semos::Purchase.buy!(member: @member, outlet: @plant, quantity: 1)
    Semos::Purchase.honor!(done, actor: @admin)
    get "#{BASE}/semos-outlets"
    s = json["hub_settings_semos_outlets"]
    assert_equal true, s["open"]
    pending = s["pending"].sole
    assert_equal [ voucher.code, 2, "Godet", "Pépinière-école", "3 Semos" ], pending.values_at("code", "quantity", "title", "pole", "amount_label")
    assert_equal "Annuler ce bon ? 3 Semos sont rendus à One, et le mouvement inverse apparaît dans son historique.", pending["cancel_confirm"]
    closed = s["closed"].sole
    assert_equal "honored", closed["status"]
    assert_equal "Remis le 20 octobre 2026", closed["closed_label"]
    assert_nil closed["cancel_confirm"]
  end

  test "typed amounts: « 1,5 » and « 1 000 » are read as v1 reads them; a word is refused on its field" do
    post "/api/v1/hub_settings/semos_outlets", params: { pole_id: @nursery.id, title: "Fruitier", price: "1,5" }, headers: SAME_ORIGIN, as: :json
    assert_response :created
    assert_equal 150, @hub.semos_outlets.find_by!(title: "Fruitier").price_cents

    patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { price: "1 000" }, headers: SAME_ORIGIN, as: :json
    assert_response :success
    assert_equal 100_000, @plant.reload.price_cents

    patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { price: "deux" }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ "invalid", "price", [ "Prix en Semos : un nombre, comme 1,5, avec deux décimales au plus." ] ], json["error"].values_at("code", "field", "messages")
    assert_equal 100_000, @plant.reload.price_cents

    patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { price: "0" }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ "price_cents" ], json["error"]["fields"]
    assert_equal [ "Prix en Semos doit être supérieur à 0" ], json["error"]["messages"]

    patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { price: "" }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal 100_000, @plant.reload.price_cents
  end

  # What a keyboard can send that is not an amount of two decimals at most:
  # refused (422 on the API, an alert on v1), never rounded, never a 500.
  UNREADABLE = [ "1,555", "1.234", "1_000", "1e9", "Infinity", "NaN", "-", "1,2,3" ].freeze
  TOO_BIG = "21474837".freeze # 2 147 483 700 centi-Semos: above the int4 column

  test "API: unreadable or out-of-range typed amounts are a 422, never rounded, never a 500" do
    UNREADABLE.each do |text|
      patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { price: text }, headers: SAME_ORIGIN, as: :json
      assert_response :unprocessable_content, text
      assert_equal [ "invalid", "price" ], json["error"].values_at("code", "field"), text
      patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { promo_amount: text }, headers: SAME_ORIGIN, as: :json
      assert_response :unprocessable_content, text
      assert_equal "promo_amount", json["error"]["field"], text
    end
    assert_equal [ 150, nil ], @plant.reload.values_at(:price_cents, :promo_amount_cents)

    patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { price: TOO_BIG }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ "price_cents" ], json["error"]["fields"]
    patch "/api/v1/hub_settings/semos_outlets/#{@plant.id}", params: { price_cents: 3_000_000_000, stock: 3_000_000_000 }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal %w[price_cents stock], json["error"]["fields"].sort
    assert_equal 150, @plant.reload.price_cents
  end

  test "v1 screen: unreadable or out-of-range typed amounts are refused with a message, never rounded, never a 500" do
    UNREADABLE.each do |text|
      patch "/hub_settings/semos_outlets/#{@plant.id}", params: { semos_outlet: { price: text } }
      assert_redirected_to "/hub_settings/semos_outlets", text
      assert_equal I18n.t("hub_settings.semos_outlets.not_a_number.price"), flash[:alert], text
      patch "/hub_settings/semos_outlets/#{@plant.id}", params: { semos_outlet: { promo_amount: text } }
      assert_equal I18n.t("hub_settings.semos_outlets.not_a_number.promo_amount"), flash[:alert], text
    end
    post "/hub_settings/semos_outlets", params: { semos_outlet: { pole_id: @nursery.id, title: "Intrus", price: "1,555" } }
    assert_redirected_to "/hub_settings/semos_outlets"
    assert_not @hub.semos_outlets.exists?(title: "Intrus")
    patch "/hub_settings/semos_outlets/#{@plant.id}", params: { semos_outlet: { price: TOO_BIG } }
    assert_redirected_to "/hub_settings/semos_outlets"
    assert_match(/Prix en Semos/, flash[:alert])
    assert_equal [ 150, nil ], @plant.reload.values_at(:price_cents, :promo_amount_cents)

    patch "/hub_settings/semos_outlets/#{@plant.id}", params: { semos_outlet: { price: "1 234,5" } }
    assert_equal 123_450, @plant.reload.price_cents, "thousands and a decimal comma still read"
  end

  test "typed promo amount: in euros, cleared by an empty text, with its activity" do
    training = @hub.training_types.create!(name: "Taille fruitière")
    patch "/api/v1/hub_settings/semos_outlets/#{@day.id}", params: { training_type_id: training.id, promo_amount: "12,50" }, headers: SAME_ORIGIN, as: :json
    assert_response :success
    assert_equal [ training.id, 1250 ], @day.reload.values_at(:training_type_id, :promo_amount_cents)

    patch "/api/v1/hub_settings/semos_outlets/#{@day.id}", params: { promo_amount: "" }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content, "an activity without an amount is refused by the model"
    assert_equal 1250, @day.reload.promo_amount_cents

    patch "/api/v1/hub_settings/semos_outlets/#{@day.id}", params: { training_type_id: "", promo_amount: "" }, headers: SAME_ORIGIN, as: :json
    assert_response :success
    assert_equal [ nil, nil ], @day.reload.values_at(:training_type_id, :promo_amount_cents)
  end

  test "another hub's outlet, pole or voucher is a 404, never a write" do
    elsewhere_pole = @other_hub.poles.create!(label: "Ailleurs")
    elsewhere = @other_hub.semos_outlets.create!(pole: elsewhere_pole, title: "Ailleurs", price_cents: 100)
    patch "/api/v1/hub_settings/semos_outlets/#{elsewhere.id}", params: { price: "9" }, headers: SAME_ORIGIN, as: :json
    assert_response :not_found
    assert_equal 100, elsewhere.reload.price_cents

    post "/api/v1/hub_settings/semos_outlets", params: { pole_id: elsewhere_pole.id, title: "Intrus", price: "1" }, headers: SAME_ORIGIN, as: :json
    assert_response :not_found
    assert_not SemosOutlet.exists?(title: "Intrus")

    open_semos!
    voucher = Semos::Purchase.buy!(member: @member, outlet: @plant, quantity: 1)
    sign_in_as users(:one)
    post switch_hub_path(@other_hub)
    patch "/api/v1/hub_settings/semos_redemptions/#{voucher.id}/honor", headers: SAME_ORIGIN, as: :json
    assert_response :not_found
    assert voucher.reload.pending?
  end

  test "honor then cancel: a closed voucher is refused with the model's message" do
    open_semos!
    voucher = Semos::Purchase.buy!(member: @member, outlet: @plant, quantity: 1)
    patch "/api/v1/hub_settings/semos_redemptions/#{voucher.id}/honor", headers: SAME_ORIGIN, as: :json
    assert_response :success
    patch "/api/v1/hub_settings/semos_redemptions/#{voucher.id}/cancel", headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ I18n.t("semos.purchase.errors.not_pending") ], json["error"]["messages"]
    assert voucher.reload.honored?
  end

  test "Marketplace: the screen reads candidates, moderators, cap; the API writes them" do
    get "#{BASE}/marketplace"
    assert_response :success
    m = json["hub_settings_marketplace"]
    assert_equal 5, m["monthly_reward_cap"]
    assert_equal [], m["moderator_ids"]
    assert_nil m["pending_rewards_label"]
    assert_includes m["candidates"].map { _1["id"] }, members(:two_member).id

    patch "/api/v1/hub_settings/marketplace", params: { moderator_ids: [ members(:two_member).id ], monthly_reward_cap: "3" }, headers: SAME_ORIGIN, as: :json
    assert_response :success
    assert_equal [ { "id" => members(:two_member).id, "name" => "Two" } ], json["marketplace"]["moderators"]
    assert_equal 3, json["marketplace"]["monthly_reward_cap"]

    get "/api/v1/hub_settings/marketplace"
    assert_equal 3, json["marketplace"]["monthly_reward_cap"]
  end

  test "Marketplace: a refused cap changes nothing, moderators included; another hub's member is ignored" do
    outsider = Member.create!(email: "ailleurs@exemple.org", name: "Ailleurs", locale: "fr")
    outsider.member_enrollments.create!(hub: @other_hub, structure: structures(:catalunya_default), status: "active")
    MarketplaceModerator.assign!(@hub, [ members(:two_member).id ])

    patch "/api/v1/hub_settings/marketplace", params: { moderator_ids: [], monthly_reward_cap: "-1" }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ "invalid", "monthly_reward_cap", [ "Le plafond doit être un nombre entier, 0 ou plus." ] ], json["error"].values_at("code", "field", "messages")
    assert_equal [ members(:two_member).id ], MarketplaceModerator.members_for(@hub).pluck(:id)
    assert_equal 5, MarketplaceReward.monthly_cap(@hub.reload)

    patch "/api/v1/hub_settings/marketplace", params: { moderator_ids: [ outsider.id, members(:one_member).id ] }, headers: SAME_ORIGIN, as: :json
    assert_response :success
    assert_equal [ members(:one_member).id ], MarketplaceModerator.members_for(@hub).pluck(:id)
  end

  test "Marketplace: an empty list with a valid cap clears every moderator" do
    MarketplaceModerator.assign!(@hub, [ members(:one_member).id, members(:two_member).id ])
    patch "/api/v1/hub_settings/marketplace", params: { moderator_ids: [], monthly_reward_cap: "0" }, headers: SAME_ORIGIN, as: :json
    assert_response :success
    assert_equal [], json["marketplace"]["moderators"]
    assert_equal 0, json["marketplace"]["monthly_reward_cap"]
    assert_empty MarketplaceModerator.members_for(@hub)
  end
end
