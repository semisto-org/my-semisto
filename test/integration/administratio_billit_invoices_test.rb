require "test_helper"

# 2026-10-20 — les factures de vente Billit à traiter : créer la recette ou
# rattacher à une recette existante, avec les mêmes refus. L'écran est retiré
# avec Billit (2026-10-29) ; l'historique et les gestes restent dans l'API.
class AdministratioBillitInvoicesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @invoice = staged_invoice(billit_order_id: "880037", order_number: "37", title: "Semisto Academy", total: 17_000)
    @stripe = @hub.revenues.create!(name: "Inscription Stripe — Journée découverte pour les pros", amount_excl_vat_cents: 17_000,
                                    vat_rate: "exempt", date: Date.new(2026, 10, 1), status: "received", received_at: Date.new(2026, 10, 1))
  end

  def staged_invoice(billit_order_id:, order_number:, title:, total:, hub: @hub)
    invoice = hub.billit_invoices.create!(
      billit_order_id: billit_order_id, order_number: order_number, title: title, counterparty: "Atelier Vert SRL",
      order_date: Date.new(2026, 10, 6), paid: true, paid_date: Date.new(2026, 10, 6),
      amount_excl_vat_cents: (total / 1.21).round, vat_cents: total - (total / 1.21).round, total_incl_vat_cents: total, vat_rate: "21"
    )
    invoice.document.attach(io: StringIO.new("%PDF-1.4 facture"), filename: "#{order_number}.pdf", content_type: "application/pdf")
    invoice
  end

  def bearer(scopes = %w[administratio])
    token = ApiToken.create!(user: @user, hub: @hub, name: "billit-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "API : la file, une facture avec ses propositions, puis rattacher" do
    get "/api/v1/administratio/billit_invoices", headers: bearer, params: { status: "pending" }
    assert_response :success
    assert_equal [ @invoice.id ], JSON.parse(response.body)["billit_invoices"].map { |i| i["id"] }

    get "/api/v1/administratio/billit_invoices/#{@invoice.id}", headers: bearer
    body = JSON.parse(response.body)["billit_invoice"]
    assert_equal [ @stripe.id ], body["candidates"].map { |c| c["id"] }
    assert body["document_url"].present?

    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/attach", headers: bearer, params: { revenue_id: @stripe.id }
    assert_response :success
    assert_equal "attached", JSON.parse(response.body).dig("billit_invoice", "status")
    assert_equal "880037", @stripe.reload.billit_order_id

    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/convert", headers: bearer
    assert_response :unprocessable_content
    assert_equal "already_processed", JSON.parse(response.body).dig("error", "code")
  end

  test "API : créer la recette, et le refus sans le scope" do
    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/convert", headers: bearer(%w[projecto])
    assert_response :forbidden

    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/convert", headers: bearer
    assert_response :created
    assert_equal "880037", JSON.parse(response.body).dig("revenue", "id").then { |id| Revenue.find(id).billit_order_id }
  end

  test "API : rattacher refuse une recette déjà liée à une autre facture Billit" do
    @stripe.update!(billit_order_id: "777")
    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/attach", headers: bearer, params: { revenue_id: @stripe.id }
    assert_response :unprocessable_content
    assert_equal "revenue_taken", JSON.parse(response.body).dig("error", "code")
  end
end
