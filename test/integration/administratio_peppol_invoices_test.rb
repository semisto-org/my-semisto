require "test_helper"

# 2026-10-21 — les factures d'achat Billit (Peppol) à traiter : le bouton
# « Récupérer les factures Peppol » sur les Dépenses, l'écran à deux volets
# (rattacher, créer la dépense, écarter) et l'API, avec les mêmes refus.
class AdministratioPeppolInvoicesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @invoice = @hub.billit_invoices.create!(
      billit_order_id: "771", direction: "cost", order_number: "00716", counterparty: "UNDO SRL BV",
      counterparty_vat: "BE0712345678", counterparty_country: "BE", peppol: true,
      order_date: Date.new(2026, 9, 24), paid: true, paid_date: Date.new(2026, 9, 25),
      amount_excl_vat_cents: 1156, vat_cents: 243, total_incl_vat_cents: 1399, vat_rate: "21",
      vat_groups: [ { "rate" => "21", "excl_cents" => 1156, "vat_cents" => 243 } ]
    )
    @invoice.document.attach(io: StringIO.new("%PDF-1.4 undo"), filename: "00716.pdf", content_type: "application/pdf")
    # La dépense née du relevé Triodos, « à compléter avec la facture PDF ».
    @banque = @hub.expenses.create!(name: "Abonnement mobile UNDO — 09/2026", supplier: "UNDO SRL BV",
                                    amount_excl_vat_cents: 1399, vat_rate: "exempt", invoice_date: Date.new(2026, 9, 25),
                                    expense_type: "services_and_goods", status: "paid", payment_type: "bank_card",
                                    payment_date: Date.new(2026, 9, 25))
  end

  test "les Dépenses portent le bouton « Récupérer les factures Peppol » et le compte des factures à traiter" do
    get administratio_expenses_path
    assert_response :success
    assert_select "[data-testid=peppol-recuperer]", text: /#{I18n.t("administratio.peppol_invoices.recuperer")}/
    assert_select "a[data-testid=peppol-a-traiter][href=?]", administratio_peppol_invoices_path
  end

  test "la file montre la facture, ce que Billit sait, et la dépense du relevé en tête" do
    get administratio_peppol_invoices_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.peppol_invoices.title")
    assert_select "[data-testid=peppol-item]", 1
    assert_select "[data-testid=peppol-badge]"
    assert_select "[data-testid=peppol-vat-groups] tbody tr", 1
    assert_match "BE0712345678", response.body
    assert_select "[data-testid=peppol-proposition]", 1
    assert_match "Abonnement mobile UNDO", response.body
    assert_select "[data-testid=peppol-pdf] iframe"
    assert_select "[data-testid=administratio-barre] a[href=?]", administratio_peppol_invoices_path
  end

  test "rattacher : la dépense reçoit le PDF, la TVA et le fournisseur de la facture" do
    assert_no_difference -> { @hub.expenses.count } do
      post attach_administratio_peppol_invoice_path(@invoice), params: { expense_id: @banque.id }
    end
    assert_redirected_to administratio_peppol_invoices_path
    @banque.reload
    assert_equal %w[00716.pdf], @banque.documents.map { |d| d.filename.to_s }
    assert_equal "21", @banque.vat_rate
    assert_equal 243, @banque.vat_cents
    assert_equal 1399, @banque.total_incl_vat_cents
    assert_equal "UNDO SRL BV", @banque.supplier_contact.organisation_name
    assert @banque.supplier_contact.organisation?
    assert_equal "attached", @invoice.reload.status

    get administratio_peppol_invoices_path(vue: "traitees")
    assert_select "[data-testid=peppol-processed-row]", 1
  end

  test "créer la dépense, puis la fiche à compléter" do
    post convert_administratio_peppol_invoice_path(@invoice)
    expense = @hub.expenses.find_by!(billit_order_id: "771")
    assert_redirected_to edit_administratio_expense_path(expense)
    assert_equal 1399, expense.total_incl_vat_cents
    assert_equal "UNDO SRL BV — facture 00716", expense.name
    assert expense.documents.attached?
  end

  test "écarter, puis remettre à traiter" do
    post ignore_administratio_peppol_invoice_path(@invoice)
    assert @invoice.reload.ignored?
    get administratio_peppol_invoices_path(vue: "traitees")
    assert_select "[data-testid=peppol-restore]"

    post restore_administratio_peppol_invoice_path(@invoice)
    assert @invoice.reload.pending?
  end

  test "chercher une autre dépense, par son nom" do
    other = @hub.expenses.create!(name: "Téléphonie du trimestre", amount_excl_vat_cents: 5_000, vat_rate: "exempt",
                                  invoice_date: Date.new(2026, 9, 1), expense_type: "services_and_goods")
    get administratio_peppol_invoices_path(facture: @invoice.id, q: "Téléphonie")
    assert_select "[data-testid=peppol-resultat]", 1
    assert_match other.name, response.body
  end

  def recuperer_avec(http)
    client = RecommandClient.new(api_key: "k", api_secret: "s", company_id: "c_42", http: http)
    stub_singleton(RecommandConfig, :configured?, -> { true }) do
      stub_singleton(SalesInvoiceDelivery, :company_id_for, ->(_s) { "c_42" }) do
        stub_singleton(RecommandClient, :from_config, ->(**) { client }) do
          post recuperer_administratio_peppol_invoices_path
        end
      end
    end
  end

  test "récupérer : une boîte vide se dit" do
    recuperer_avec(->(*) { [ 200, { "documents" => [] }.to_json ] })
    assert_redirected_to administratio_peppol_invoices_path
    assert_equal I18n.t("flash.administratio_peppol_invoices.recommand_recuperees", count: 0), flash[:notice]
  end

  test "récupérer : Recommand injoignable se dit, sans rien casser" do
    recuperer_avec(->(*) { raise SocketError, "getaddrinfo" })
    assert_redirected_to administratio_peppol_invoices_path
    assert_equal I18n.t("flash.administratio_peppol_invoices.recommand_injoignable"), flash[:notice]
  end

  test "récupérer : sans configuration Recommand, le dire" do
    stub_singleton(RecommandConfig, :configured?, -> { false }) do
      post recuperer_administratio_peppol_invoices_path
    end
    assert_equal I18n.t("flash.administratio_peppol_invoices.non_configure"), flash[:alert]
  end

  test "la facture d'un autre hub est introuvable" do
    foreign = hubs(:catalunya).billit_invoices.create!(billit_order_id: "999", direction: "cost", total_incl_vat_cents: 100)
    post convert_administratio_peppol_invoice_path(foreign)
    assert_response :not_found
  end

  # ── API ─────────────────────────────────────────────────────────────────────

  def bearer(scopes = %w[administratio])
    token = ApiToken.create!(user: @user, hub: @hub, name: "peppol-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "API : les achats, une facture avec ses dépenses notées, puis rattacher" do
    get "/api/v1/administratio/billit_invoices", headers: bearer, params: { direction: "cost" }
    assert_response :success
    rows = JSON.parse(response.body)["billit_invoices"]
    assert_equal [ @invoice.id ], rows.map { |i| i["id"] }
    assert_equal "cost", rows.first["direction"]

    get "/api/v1/administratio/billit_invoices/#{@invoice.id}", headers: bearer
    body = JSON.parse(response.body)["billit_invoice"]
    assert_equal [ @banque.id ], body["candidates"].map { |c| c["id"] }
    assert body["candidates"].first["raisons"].any?
    assert_equal 1, body["vat_groups"].size

    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/attach", headers: bearer, params: { expense_id: @banque.id }
    assert_response :success
    assert_equal "attached", JSON.parse(response.body).dig("billit_invoice", "status")
    assert_equal "771", @banque.reload.billit_order_id
  end

  test "API : créer la dépense, ou écarter" do
    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/ignore", headers: bearer
    assert_response :success
    assert_equal "ignored", JSON.parse(response.body).dig("billit_invoice", "status")

    @invoice.reload.restore!
    post "/api/v1/administratio/billit_invoices/#{@invoice.id}/convert", headers: bearer
    assert_response :created
    assert_equal "771", Expense.find(JSON.parse(response.body).dig("expense", "id")).billit_order_id
  end

  # 2026-10-29 — phase 3 : la boîte Recommand.eu est relevée par le même bouton.
  test "Récupérer relève la boîte Recommand" do
    document = { "id" => "doc_R1", "type" => "invoice", "createdAt" => "2026-10-28T08:00:00Z", "parsed" => {
      "invoiceNumber" => "F-88", "issueDate" => "2026-10-27",
      "seller" => { "name" => "Pépinière du Bocq", "vatNumber" => "BE0412345678", "country" => "BE" },
      "totals" => { "taxExclusiveAmount" => "100.00", "taxInclusiveAmount" => "106.00", "payableAmount" => "106.00" },
      "vat" => { "totalVatAmount" => "6.00", "subtotals" => [ { "taxableAmount" => "100.00", "vatAmount" => "6.00", "percentage" => "6.00" } ] }
    } }
    http = lambda do |_verb, uri, _headers, _body|
      case uri.path
      when "/api/v1/inbox" then [ 200, { "documents" => [ { "id" => "doc_R1" } ] }.to_json ]
      when "/api/v1/documents/doc_R1" then [ 200, { "document" => document }.to_json ]
      when %r{/render/pdf\z} then [ 200, "%PDF-1.4" ]
      else [ 200, { "success" => true }.to_json ]
      end
    end
    client = RecommandClient.new(api_key: "k", api_secret: "s", company_id: "c_42", http: http)

    stub_singleton(RecommandConfig, :configured?, -> { true }) do
      stub_singleton(SalesInvoiceDelivery, :company_id_for, ->(_s) { "c_42" }) do
        stub_singleton(RecommandClient, :from_config, ->(**) { client }) do
          post recuperer_administratio_peppol_invoices_path
        end
      end
    end

    assert_redirected_to administratio_peppol_invoices_path
    assert_equal I18n.t("flash.administratio_peppol_invoices.recommand_recuperees", count: 1), flash[:notice]
    invoice = @hub.billit_invoices.cost.pending.find_by!(billit_order_id: "doc_R1")
    get administratio_peppol_invoices_path(facture: invoice.id)
    assert_select "[data-testid=peppol-badge]", text: /Recommand/
  end
end
