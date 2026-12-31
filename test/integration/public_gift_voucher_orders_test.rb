require "test_helper"

# 2026-12-15, l'offre entreprises : la page publique de commande
# /gift-vouchers/:hub/business, puis le suivi /gift-vouchers/orders/:token,
# qui ne montre les codes et le PDF qu'une fois la facture payée.
class PublicGiftVoucherOrdersTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    structures(:semisto_asbl).update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir")
    @type = @hub.training_types.create!(name: "Semisto Experience")
    @kind = @hub.gift_voucher_kinds.create!(name: "Semisto Experience", training_type: @type, price_cents: 5_000, duo_price_cents: 9_000, vat_rate: "21")
    @hub.update!(gift_voucher_discount_threshold: 10, gift_voucher_discount_percent: 10)
  end

  def form(items: { @kind.id.to_s => { "1" => "8", "2" => "2" } }, **overrides)
    { order: { items: items, company_name: "Fictive SRL", vat_number: "", street: "Rue des Tilleuls 3", postal_code: "5000",
               city: "Namur", country: "BE", contact_name: "Lina Fictive", contact_email: "lina@exemple.org",
               message: "Merci !", illustration: "fete" }.merge(overrides) }
  end

  test "hub inconnu ou sans bon en vente : 404 plat" do
    get public_gift_voucher_business_path("nexistepas")
    assert_response :not_found
    @kind.update!(active: false)
    get public_gift_voucher_business_path(@hub.slug)
    assert_response :not_found
  end

  test "la page montre les prix et le palier de remise" do
    get public_gift_voucher_business_path(@hub.slug)
    assert_response :success
    assert_select "[data-testid=quantity-#{@kind.id}-1]"
    assert_select "[data-testid=quantity-#{@kind.id}-2]"
    assert_select "[data-testid=discount-rule]", text: /10 % de remise dès 10 bons/
    # 2026-12-15, Michael : montants HTVA, puis TVA et total TVAC à payer.
    assert_select "[data-testid=business-kind-#{@kind.id}]", text: /41,32 € HTVA le bon/
    assert_select "[data-testid=summary-net]"
    assert_select "[data-testid=summary-vat]"
    assert_select "[data-testid=order-summary]", text: /TVA 21 %.*À payer TVAC/m
  end

  test "commander : bons en attente aux prix du hub (remise comprise), confirmation, facture lancée, page de suivi" do
    assert_difference -> { GiftVoucherOrder.count } => 1, -> { GiftVoucher.count } => 10 do
      assert_enqueued_jobs 1, only: GiftVoucherOrderInvoiceJob do
        post public_gift_voucher_business_path(@hub.slug), params: form.deep_merge(order: { total_cents: 1 })
      end
    end
    order = GiftVoucherOrder.last
    assert_equal 10, order.discount_percent
    assert_equal 8 * 4_500 + 2 * 8_100, order.total_cents
    assert_redirected_to public_gift_voucher_order_path(order.access_token, from: "order")

    follow_redirect!
    assert_response :success
    assert_select "[data-testid=order-thanks]"
    assert_select "[data-testid=order-net]", text: /431,40 €/
    assert_select "[data-testid=order-vat]", text: /90,60 €/
    assert_select "[data-testid=order-total]", text: /522,00 €/
    assert_select "[data-testid=order-vouchers]", count: 0

    perform_enqueued_jobs(only: GiftVoucherOrderInvoiceJob)
    get public_gift_voucher_order_path(order.access_token)
    assert_select "[data-testid=order-next]", text: /\+\+\+/
    get public_gift_voucher_order_pdf_path(order.access_token)
    assert_response :not_found
  end

  test "une fois la facture payée : les codes, le PDF de tous les bons et celui d'un bon" do
    post public_gift_voucher_business_path(@hub.slug), params: form(items: { @kind.id.to_s => { "1" => "2" } })
    order = GiftVoucherOrder.last
    order.invoice!
    order.sales_invoice.revenue.update!(status: "received", received_at: Date.current)

    get public_gift_voucher_order_path(order.access_token)
    assert_select "[data-testid=order-vouchers]", text: /#{order.gift_vouchers.first.code}/
    get public_gift_voucher_order_pdf_path(order.access_token)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_equal 2, HexaPDF::Document.new(io: StringIO.new(response.body)).pages.count

    get public_gift_voucher_order_pdf_path(order.access_token, code: order.gift_vouchers.first.code)
    assert_equal 1, HexaPDF::Document.new(io: StringIO.new(response.body)).pages.count
    get public_gift_voucher_order_pdf_path(order.access_token, code: "CADEAU-XXXX-XXXX")
    assert_response :not_found
  end

  test "jeton inconnu ou commande annulée : 404 plat" do
    get public_gift_voucher_order_path("inconnu")
    assert_response :not_found
    post public_gift_voucher_business_path(@hub.slug), params: form
    order = GiftVoucherOrder.last
    order.cancel!
    get public_gift_voucher_order_path(order.access_token)
    assert_response :not_found
  end

  test "aucun bon, ou un champ manquant : le formulaire revient avec l'erreur" do
    assert_no_difference -> { GiftVoucherOrder.count } do
      post public_gift_voucher_business_path(@hub.slug), params: form(items: {})
    end
    assert_response :unprocessable_entity
    assert_no_difference -> { GiftVoucherOrder.count } do
      post public_gift_voucher_business_path(@hub.slug), params: form(contact_email: "")
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=order-errors]"
    assert_select "input[name='order[items][#{@kind.id}][1]'][value='8']"
  end

  test "le pot de miel ne crée rien" do
    assert_no_difference -> { GiftVoucherOrder.count } do
      post public_gift_voucher_business_path(@hub.slug), params: form.merge(website: "spam")
    end
  end

  # 2026-12-15, Michael : « éviter toute erreur à l'envoi via Peppol ».
  test "le numéro de TVA se vérifie au registre VIES pendant la frappe, et la commande refuse un numéro inactif" do
    ClientLives.default_http = ->(_uri) { [ 200, { isValid: true, name: "Exemple SRL", address: "Rue Exemple 1\n5000 Namur" }.to_json ] }
    get public_gift_voucher_vat_lookup_path(@hub.slug, vat: "BE 0790.631.657")
    assert_response :success
    data = response.parsed_body
    assert_equal true, data["found"]
    assert_equal "Exemple SRL", data["name"]
    assert_equal "5000", data["postal_code"]
    assert_not data.key?("peppol_address")

    get public_gift_voucher_vat_lookup_path(@hub.slug, vat: "BE0790631658")
    assert_response :unprocessable_entity

    ClientLives.default_http = ->(_uri) { [ 200, { isValid: false }.to_json ] }
    assert_no_difference -> { GiftVoucherOrder.count } do
      post public_gift_voucher_business_path(@hub.slug), params: form(vat_number: "BE0790631657")
    end
    assert_select "[data-testid=order-errors]", text: /registre TVA européen/
  ensure
    ClientLives.default_http = SILENT_LIVES
  end

  test "registre VIES injoignable : la commande passe quand même" do
    assert_difference -> { GiftVoucherOrder.count } => 1 do
      post public_gift_voucher_business_path(@hub.slug), params: form(vat_number: "BE0790631657")
    end
  end
end
