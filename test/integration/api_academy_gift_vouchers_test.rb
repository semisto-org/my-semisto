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
end
