require "test_helper"

# Semos, phase 7 (epic #826, D17, D19, D21, D29, P33, P50, ISC-1607) — les
# débouchés : le membre achète dans My Semisto après confirmation, l'admin pose
# le catalogue et remet ou annule les bons dans Réglages, et l'API en est le
# miroir (sans l'achat, qui reste un geste du membre).
class SemosOutletsTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 1)
    SemosAccount.ensure_for!(@hub)
    @member = members(:one_member)
    @admin = users(:one)
    @plant = @hub.semos_outlets.create!(pole: @nursery, title: "Godet", price_cents: 100, member_yearly_cap: 30, pole_wide_cap: true)
    @day = @hub.semos_outlets.create!(pole: @academy, title: "Journée de module", price_cents: 300, stock: 3)
  end

  teardown do
    MySemisto::AuthThrottle.reset!
    travel_back
  end

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def activate! = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)

  def assert_body(text) = assert_match CGI.escapeHTML(text), response.body

  def bearer(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "semos-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def json = JSON.parse(response.body)

  # ── My Semisto ─────────────────────────────────────────────────────────────

  # 2026-11-03 (Michael) : les débouchés vivent dans la marketplace, sous
  # « Proposé par Semisto » ; l'ancienne page y renvoie.
  test "« Dépenser mes Semos » renvoie vers la marketplace ; sans portefeuille, elle invite à l'activer" do
    sign_in_portal
    get "/my/semos/spend"
    assert_redirected_to "/my/marketplace?filter=semisto"
    follow_redirect!
    assert_response :success
    assert_body I18n.t("marketplace.semisto.no_wallet")
    assert_select "[data-testid=marketplace-outlet]", 2
    assert_select "[data-testid=marketplace-listings]", 0

    get "/my/marketplace/semisto/#{@day.id}"
    assert_response :success
    assert_body I18n.t("marketplace.semisto.no_wallet")
    assert_select "[data-testid=semos-outlet-form]", 0
  end

  test "le membre voit les débouchés dans la marketplace, ce qu'il peut dépenser, et un lien depuis Mes Semos" do
    activate!
    @hub.semos_outlets.create!(pole: @nursery, title: "Retiré", price_cents: 100, active: false)
    sign_in_portal
    get "/my/semos"
    assert_select "[data-testid=semos-spend-link][href='/marketplace?filter=semisto']"

    get "/my/marketplace?filter=semisto"
    assert_response :success
    assert_select "[data-testid=marketplace-outlet]", 2
    assert_select "[data-testid=marketplace-outlet]", text: /Retiré/, count: 0
    assert_select "[data-testid=marketplace-outlet] a[href$='/marketplace/semisto/#{@day.id}']"
    assert_body "Ton solde\u00A0: 5 Semos. Avec le découvert, tu peux dépenser jusqu'à 10 Semos."
    assert_select "[data-testid=semos-redemptions]"

    get "/my/marketplace/semisto/#{@plant.id}"
    assert_response :success
    assert_select "[data-testid=semos-outlet-cap]", text: /il t'en reste 30/
    assert_select "[data-testid=semos-outlet-form][action$='/marketplace/semisto/#{@plant.id}/buy']"
    get "/my/marketplace/semisto/#{@day.id}"
    assert_select "[data-testid=semos-outlet-stock]", text: "Plus que 3 en Semos"

    retired = @hub.semos_outlets.find_by(title: "Retiré")
    get "/my/marketplace/semisto/#{retired.id}"
    assert_response :not_found
  end

  test "acheter demande la case de confirmation ; confirmé, le bon apparaît et le solde baisse" do
    wallet = activate!
    sign_in_portal
    post "/my/marketplace/semisto/#{@day.id}/buy", params: { quantity: 1 }
    assert_redirected_to "/my/marketplace/semisto/#{@day.id}#acheter"
    follow_redirect!
    assert_body I18n.t("my_semisto.semos_outlets.confirm_required")
    assert_equal 0, SemosRedemption.count

    post "/my/marketplace/semisto/#{@day.id}/buy", params: { quantity: 1, confirm: "1" }
    voucher = SemosRedemption.last
    assert_redirected_to "/my/marketplace/semisto/#{@day.id}#bon-#{voucher.code}"
    follow_redirect!
    assert_body "C'est fait. Ton bon #{voucher.code} t'attend ci-dessous\u00A0: présente-le à Academy."
    assert_select "[data-testid=semos-redemption-code]", text: voucher.code
    assert_equal 200, wallet.balance_cents
    assert_equal 2, @day.reload.stock

    get "/my/marketplace?filter=semisto"
    assert_select "[data-testid=semos-redemption-code]", text: voucher.code
  end

  test "l'ancienne adresse d'achat achète toujours (un formulaire resté ouvert)" do
    wallet = activate!
    sign_in_portal
    post "/my/semos/spend/#{@day.id}", params: { quantity: 1, confirm: "1" }
    voucher = SemosRedemption.last
    assert_redirected_to "/my/marketplace/semisto/#{@day.id}#bon-#{voucher.code}"
    assert_equal 200, wallet.balance_cents
  end

  test "un refus du registre (plancher) ou du débouché (stock) s'affiche en clair" do
    activate!
    sign_in_portal
    post "/my/marketplace/semisto/#{@day.id}/buy", params: { quantity: 3, confirm: "1" } # 9 Semos : 5 − 9 = −4, au-dessus du plancher
    post "/my/marketplace/semisto/#{@plant.id}/buy", params: { quantity: 2, confirm: "1" } # −6 : sous le plancher
    follow_redirect!
    assert_body "Solde insuffisant"
    assert_equal 1, SemosRedemption.count

    get "/my/marketplace/semisto/#{@day.id}"
    assert_select "[data-testid=semos-outlet-unavailable]", text: I18n.t("my_semisto.semos_outlets.sold_out")
    get "/my/marketplace?filter=semisto"
    assert_select "[data-testid=marketplace-outlet]", text: /#{I18n.t("my_semisto.semos_outlets.sold_out")}/
  end

  test "un admin qui ouvre le portail d'un membre ne peut pas dépenser à sa place" do
    activate!
    hub = @admin.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: hub)
    contact = hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com", member: @member)
    sign_in_as @admin
    post impersonate_contacto_contact_path(contact)
    get "/my/auth/verify", params: { token: Rack::Utils.parse_query(URI(response.location).query)["token"] }

    get "/my/marketplace/semisto/#{@day.id}"
    assert_response :success
    post "/my/marketplace/semisto/#{@day.id}/buy", params: { quantity: 1, confirm: "1" }
    follow_redirect!
    assert_body I18n.t("my_semisto.semos_outlets.impersonation_refused")
    assert_equal 0, SemosRedemption.count
  end

  test "le guide publie le catalogue et dit au membre ce qu'il lui reste" do
    activate!
    sign_in_portal
    get "/my/semos/guide/spend"
    assert_response :success
    assert_select "[data-testid=semos-guide-outlet]", 2
    assert_select "[data-testid=semos-guide-outlets]", text: /30 par an, plafond commun du pôle/
    assert_select "[data-testid=semos-guide-personal]", text: /Il te reste 30 achats cette année sur le plafond commun de Pépinière-école/
    assert_select "[data-testid=semos-guide-paragraph] .my-semos-soon", 0 # pôles et transferts entre membres : tout est en service (ISC-1609)
  end

  # ── Réglages du hub ────────────────────────────────────────────────────────

  test "l'admin pose le catalogue ratifié, ajoute et retouche un débouché" do
    @hub.semos_outlets.destroy_all
    sign_in_as @admin
    post switch_hub_path(@hub)
    # La page v1 redirige vers l'écran React, qui lit l'API : catalogue vide avant, 5 débouchés posés après.
    get "/hub_settings/semos_outlets"
    assert_redirected_to "/app/hub/settings/semos-outlets"
    get "/api/v1/my/hub/settings/semos-outlets"
    assert_equal [], JSON.parse(response.body)["hub_reglages_semos_outlets"]["catalogue"], "catalogue vide : l'écran offre de poser le catalogue ratifié"

    post "/hub_settings/semos_outlets/seed_ratified"
    assert_equal 5, @hub.semos_outlets.count
    assert @hub.semos_outlets.none?(&:active?)
    get "/api/v1/my/hub/settings/semos-outlets"
    set = JSON.parse(response.body)["hub_reglages_semos_outlets"]["catalogue"].flat_map { |c| c["outlets"] }
    assert_equal 5, set.size
    assert set.none? { |o| o["active"] }, "posés fermés : l'admin ouvre chacun"

    post "/hub_settings/semos_outlets", params: { semos_outlet: { pole_id: @academy.id, title: "Visite d'Ottignies", price: "2,5", stock: "", active: "1" } }
    visit_outlet = @hub.semos_outlets.find_by(title: "Visite d'Ottignies")
    assert_equal 250, visit_outlet.price_cents
    assert_nil visit_outlet.stock

    patch "/hub_settings/semos_outlets/#{visit_outlet.id}", params: { semos_outlet: { price: "3", stock: "4", active: "0" } }
    assert_equal [ 300, 4, false ], visit_outlet.reload.values_at(:price_cents, :stock, :active)
  end

  test "un bon de visite : l'admin choisit l'activité et le montant, le membre reçoit son code promo" do
    visit = @hub.training_types.create!(name: "Visite de jardin-forêt")
    sign_in_as @admin
    post switch_hub_path(@hub)
    get "/api/v1/my/hub/settings/semos-outlets"
    assert_includes JSON.parse(response.body)["hub_reglages_semos_outlets"]["training_types"].map { |t| t["name"] }, "Visite de jardin-forêt",
                    "l'admin peut choisir l'activité du bon"
    post "/hub_settings/semos_outlets", params: { semos_outlet: { pole_id: @academy.id, title: "Bon visite", price: "2",
                                                                  training_type_id: visit.id, promo_amount: "20,50", active: "1" } }
    outlet = @hub.semos_outlets.find_by(title: "Bon visite")
    assert_equal [ visit.id, 2_050 ], outlet.values_at(:training_type_id, :promo_amount_cents)
    patch "/hub_settings/semos_outlets/#{outlet.id}", params: { semos_outlet: { promo_amount: "20" } }
    assert_equal 2_000, outlet.reload.promo_amount_cents

    activate!
    sign_in_portal
    get "/my/marketplace/semisto/#{outlet.id}"
    assert_select "[data-testid=semos-outlet-promo]", text: /code promo de 20,00 €, à usage unique, pour t'inscrire à Visite de jardin-forêt/
    post "/my/marketplace/semisto/#{outlet.id}/buy", params: { quantity: 1, confirm: "1" }
    voucher = SemosRedemption.last
    follow_redirect!
    assert_body "C'est fait. Ton code promo SEMOS-#{voucher.code} t'attend ci-dessous\u00A0: saisis-le en t'inscrivant à Visite de jardin-forêt."
    assert_select "[data-testid=semos-redemption-promo]", text: /SEMOS-#{voucher.code}/
    assert_select "[data-testid=semos-redemption-promo]", text: /20,00 € de réduction/
  end

  test "l'admin remet un bon, en annule un autre (Semos rendus) ; un simple membre n'entre pas" do
    wallet = activate!
    voucher = Semos::Purchase.buy!(member: @member, outlet: @day, quantity: 1)
    other = Semos::Purchase.buy!(member: @member, outlet: @plant, quantity: 2)
    sign_in_as @admin
    post switch_hub_path(@hub)
    get "/hub_settings?ancienne=1"
    assert_select "[data-testid=hub-settings-semos-outlets-link]", text: /2 bons à remettre/
    get "/api/v1/my/hub/settings/semos-outlets"
    assert_equal 2, JSON.parse(response.body)["hub_reglages_semos_outlets"]["pending"].size, "deux bons à remettre"

    patch "/hub_settings/semos_outlets/vouchers/#{voucher.id}/honor"
    assert voucher.reload.honored?
    assert_equal @admin, voucher.honored_by
    patch "/hub_settings/semos_outlets/vouchers/#{other.id}/cancel"
    assert other.reload.cancelled?
    assert_equal 200, wallet.balance_cents # 5 − 3, les 2 du godet rendus

    delete session_path
    sign_in_as users(:two)
    get "/hub_settings/semos_outlets"
    assert_response :redirect
    assert_not_equal "/hub_settings/semos_outlets", URI(response.location).path
  end

  # ── API ────────────────────────────────────────────────────────────────────

  test "API : lire, poser, retoucher, catalogue ratifié ; un simple membre est refusé" do
    get "/api/v1/hub_settings/semos_outlets", headers: bearer(@admin)
    assert_response :success
    assert_equal [ "Godet", "Journée de module" ], json["semos_outlets"].map { _1["title"] }

    post "/api/v1/hub_settings/semos_outlets", headers: bearer(@admin),
         params: { pole_id: @academy.id, title: "Visite", price_cents: 200 }, as: :json
    assert_response :created
    id = json.dig("semos_outlet", "id")
    patch "/api/v1/hub_settings/semos_outlets/#{id}", headers: bearer(@admin), params: { active: false }, as: :json
    assert_response :success
    refute json.dig("semos_outlet", "on_sale")

    post "/api/v1/hub_settings/semos_outlets", headers: bearer(@admin), params: { pole_id: @academy.id, title: "Gratuit", price_cents: 0 }, as: :json
    assert_response :unprocessable_content

    post "/api/v1/hub_settings/semos_outlets/seed_ratified", headers: bearer(@admin)
    assert_response :created

    get "/api/v1/hub_settings/semos_outlets", headers: bearer(users(:two))
    assert_response :forbidden
  end

  test "API : les bons se lisent, se remettent et s'annulent ; deux fois, c'est refusé" do
    activate!
    voucher = Semos::Purchase.buy!(member: @member, outlet: @day, quantity: 1)
    get "/api/v1/hub_settings/semos_redemptions", headers: bearer(@admin), params: { status: "pending" }
    assert_equal [ voucher.code ], json["semos_redemptions"].map { _1["code"] }

    patch "/api/v1/hub_settings/semos_redemptions/#{voucher.id}/cancel", headers: bearer(@admin)
    assert_response :success
    assert_equal "cancelled", json.dig("semos_redemption", "status")
    patch "/api/v1/hub_settings/semos_redemptions/#{voucher.id}/honor", headers: bearer(@admin)
    assert_response :unprocessable_content
    assert_equal "not_pending", json.dig("error", "code")

    get "/api/v1/openapi", headers: bearer(@admin)
    %w[/hub_settings/semos_outlets /hub_settings/semos_redemptions/{id}/cancel].each do |path|
      assert json["paths"].key?(path), "#{path} absent de l'OpenAPI servi"
    end
  end
end
