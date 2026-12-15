require "test_helper"

# 2026-12-09, l'écran « Bons-cadeaux » de l'Academy et ses gestes, par l'API,
# sous la lentille `academio`.
class ApiAcademyGiftVouchersTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @type = @hub.training_types.create!(name: "Semaine Focus")
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
  end

  def headers_for(scopes)
    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def academio_headers = (@academio_headers ||= headers_for(%w[academio]))

  test "sans le scope academio : 403" do
    get "/api/v1/my/academy/gift-vouchers", headers: headers_for(%w[projecto])
    assert_response :forbidden
  end

  test "créer, lire, désactiver un type ; supprimer refusé une fois vendu" do
    post "/api/v1/academio/gift_voucher_kinds", params: { name: "Semaine Focus", training_type_id: @type.id, price_euros: "980", duo_price_euros: "1800", vat_rate: "21" }, headers: academio_headers
    assert_response :created
    kind_id = JSON.parse(response.body).dig("gift_voucher_kind", "id")

    get "/api/v1/my/academy/gift-vouchers", headers: academio_headers
    assert_response :success
    page = JSON.parse(response.body)["academy_gift_vouchers"]
    assert_equal [ [ 98_000, 180_000 ] ], page["types"].map { [ _1["prix_cents"], _1["prix_duo_cents"] ] }
    assert_includes page["lien_public"], "/gift-vouchers/#{@hub.slug}"
    assert_includes page["sous_onglets"].map { _1["cle"] }, "gift_vouchers"

    kind = GiftVoucherKind.find(kind_id)
    voucher = GiftVoucher.order!(kind: kind, places: 1, buyer_name: "Léa Fictive", buyer_email: "lea@exemple.org",
                                 recipient_name: "Tom", delivery: "buyer")
    delete "/api/v1/academio/gift_voucher_kinds/#{kind_id}", headers: academio_headers
    assert_response :conflict

    patch "/api/v1/academio/gift_voucher_kinds/#{kind_id}", params: { active: false }, headers: academio_headers
    assert_response :success
    assert_not kind.reload.active?

    post "/api/v1/academio/gift_vouchers/#{voucher.id}/cancel", headers: academio_headers
    assert_response :success
    assert voucher.reload.cancelled?
  end

  test "offre entreprises : palier de remise, commandes, relance de la facture et annulation" do
    structures(:semisto_asbl).update!(iban: "")
    kind = @hub.gift_voucher_kinds.create!(name: "Semaine Focus", training_type: @type, price_cents: 98_000, duo: false, vat_rate: "6")

    patch "/api/v1/academio/gift_voucher_settings", params: { discount_threshold: 5, discount_percent: 10 }, headers: academio_headers
    assert_response :success
    assert_equal({ "seuil" => 5, "pourcentage" => 10 }, JSON.parse(response.body)["remise"])
    patch "/api/v1/academio/gift_voucher_settings", params: { discount_percent: 80 }, headers: academio_headers
    assert_response :unprocessable_entity

    order = GiftVoucherOrder.place!(hub: @hub.reload, items: [ { kind_id: kind.id, places: 1, quantity: 5 } ], company_name: "Fictive SRL",
                                    street: "Rue des Tilleuls 3", postal_code: "5000", city: "Namur",
                                    contact_name: "Lina Fictive", contact_email: "lina@exemple.org")
    order.invoice!
    get "/api/v1/my/academy/gift-vouchers", headers: academio_headers
    page = JSON.parse(response.body)["academy_gift_vouchers"]
    assert_includes page["lien_entreprises"], "/gift-vouchers/#{@hub.slug}/business"
    commande = page["commandes"].first
    assert_equal [ "Fictive SRL", 5, 10, "ordered" ], commande.values_at("entreprise", "bons", "remise_pourcentage", "etat")
    assert commande["erreur_facture"].present?
    assert_equal [ { "type" => "Semaine Focus", "places" => 1, "quantite" => 5, "prix_cents" => 88_200 } ], commande["lignes"]
    assert page["bons"].all? { _1["commande_id"] == order.id }

    structures(:semisto_asbl).update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir")
    post "/api/v1/academio/gift_voucher_orders/#{order.id}/invoice", headers: academio_headers
    assert_response :success
    assert_equal "invoiced", JSON.parse(response.body).dig("commande", "etat")
    assert JSON.parse(response.body).dig("commande", "facture", "numero").present?

    post "/api/v1/academio/gift_voucher_orders/#{order.id}/cancel", headers: academio_headers
    assert_response :success
    assert order.reload.cancelled?
    post "/api/v1/academio/gift_voucher_orders/#{order.id}/invoice", headers: academio_headers
    assert_response :conflict
  end

  test "offre entreprises : une commande d'un autre hub est introuvable" do
    other = hubs(:catalunya)
    type = other.training_types.create!(name: "Autre")
    kind = other.gift_voucher_kinds.create!(name: "Autre", training_type: type, price_cents: 5_000, duo: false, vat_rate: other.vat_rate_options.first)
    order = GiftVoucherOrder.place!(hub: other, items: [ { kind_id: kind.id, places: 1, quantity: 1 } ], company_name: "Ailleurs SL",
                                    street: "Carrer 1", postal_code: "08001", city: "Barcelona", country: "ES",
                                    contact_name: "Pau Fictiu", contact_email: "pau@exemple.org")
    post "/api/v1/academio/gift_voucher_orders/#{order.id}/cancel", headers: academio_headers
    assert_response :not_found
    assert_not order.reload.cancelled?
  end
end
