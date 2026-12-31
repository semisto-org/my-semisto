require "test_helper"

# A9 : Administratif › Factures de vente en API, jumeau du tableau v1
# (`Administratio::SalesInvoicesController#index`, `_rangee`) et de la fiche du
# panneau (`_fiche`) : onglets, totaux sur tout le filtre, lignes dessinées sans
# appel par ligne, et les gestes (émettre, marquer envoyée, note de crédit)
# avec leurs codes nommés et le verrou d'exercice. Rien ne part vers
# l'extérieur : aucun de ces gestes n'envoie la facture.
class ApiAdministratioInvoicesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "factures", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = structures(:semisto_asbl)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 39)
    @client = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Mertens", email: "florence@exemple.org",
                                    street: "Rue des Saules 4", postal_code: "4000", city: "Liège", country: "BE")
  end

  def draft_invoice(price = "100,00", hub: @hub, structure: @structure, contact: @client, **attrs)
    invoice = hub.sales_invoices.new({ structure: structure, contact: contact, title: "Conception de votre forêt comestible" }.merge(attrs))
    invoice.lines.build(description: "Conception", quantity: 1, unit_price_euros: price, vat_rate: "21")
    invoice.save!
    invoice
  end

  def body = response.parsed_body
  def code = body.dig("error", "code")
  def rows = body["sales_invoices"].index_by { _1["id"] }
  def gesture(invoice, path, **params)
    post "/api/v1/administratio/sales_invoices/#{invoice.id}/#{path}", params: params, headers: @auth, as: :json
  end

  def close_2025
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
  end

  test "sans jeton : 401 ; sans le scope administratio : 403" do
    get "/api/v1/administratio/sales_invoices"
    assert_response :unauthorized
    other = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/sales_invoices", headers: { "Authorization" => "Bearer #{other.raw_token}" }
    assert_response :forbidden
  end

  test "le tableau : onglets, compteurs, totaux sur tout le filtre, les notes de crédit se retranchent" do
    issued = draft_invoice("100,00").issue!(@user)
    note = issued.build_credit_note(@user)
    note.save!
    note.issue!(@user)
    draft_invoice("50,00", title: "Taille fruitière")
    draft_invoice("9,00", hub: @other_hub, structure: Structure.default_for(@other_hub), contact: nil, title: "Ailleurs")

    get "/api/v1/administratio/sales_invoices", headers: @auth
    assert_response :success
    assert_equal({ "draft" => 1, "issued" => 2 }, body["counts"])
    assert_equal 3, body["count_all"]
    # 121 − 121 + 60,50 : la note de crédit annule la facture.
    assert_equal({ "count" => 3, "amount_excl_vat_cents" => 5_000, "total_incl_vat_cents" => 6_050, "issued_incl_vat_cents" => 0 }, body["totals"])
    assert_equal [ 5_000, false ], body.values_at("cap", "capped")

    get "/api/v1/administratio/sales_invoices", params: { status: "issued" }, headers: @auth
    assert_equal [ "issued", 2 ], [ body["status"], body["sales_invoices"].size ]
    assert_equal({ "draft" => 1, "issued" => 2 }, body["counts"], "les compteurs restent ceux de la recherche, avant l'onglet")
    assert_equal [ 12_100, -12_100 ].sort, body["sales_invoices"].pluck("signed_total_incl_vat_cents").sort

    get "/api/v1/administratio/sales_invoices", params: { q: "Taille" }, headers: @auth
    assert_equal [ "Taille fruitière" ], body["sales_invoices"].pluck("title")
    assert_equal 6_050, body.dig("totals", "total_incl_vat_cents")
  end

  test "une ligne se dessine sans appel par ligne : client, structure, pôle, envoi, encaissement, cellules" do
    issued = draft_invoice.issue!(@user)
    issued.revenue.update!(status: "received", received_at: Date.current)
    draft = draft_invoice("20,00")

    get "/api/v1/administratio/sales_invoices", headers: @auth
    row = rows[issued.id]
    assert_equal [ 39, "39", "Florence Mertens", { "id" => @structure.id, "name" => @structure.name } ],
                 row.values_at("number", "reference", "buyer_name", "structure")
    assert_equal [ "issued", true, false, [] ], row.values_at("status", "received", "sent", "edit_fields")
    assert_equal [ "draft", %w[title due_date], nil ], rows[draft.id].values_at("status", "edit_fields", "number")
    assert_nil row["lines"], "les lignes sont sur la fiche"
  end

  test "pas de requête par ligne : le nombre de requêtes ne grandit pas avec les factures" do
    count = lambda do
      n = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| n += 1 unless p[:name] == "SCHEMA" || p[:cached] }
      get "/api/v1/administratio/sales_invoices", headers: @auth
      ActiveSupport::Notifications.unsubscribe(subscriber)
      n
    end
    2.times { draft_invoice.issue!(@user) }
    before = count.call
    6.times { draft_invoice.issue!(@user) }
    draft_invoice
    assert_equal before, count.call
  end

  test "le plafond se dit (capped), les totaux couvrent quand même tout le filtre" do
    3.times { draft_invoice("10,00") }
    Api::V1::Administratio::SalesInvoicesController.cap = 2
    get "/api/v1/administratio/sales_invoices", headers: @auth
    assert_equal [ 2, true, 2 ], [ body["cap"], body["capped"], body["sales_invoices"].size ]
    assert_equal [ 3, 3_630 ], body["totals"].values_at("count", "total_incl_vat_cents")
  ensure
    Api::V1::Administratio::SalesInvoicesController.cap = Api::V1::Administratio::SalesInvoicesController::CAP
  end

  test "la fiche : la facture entière, ses liens, le PDF servi par Rails et les gestes permis" do
    issued = draft_invoice.issue!(@user)
    get "/api/v1/administratio/sales_invoices/#{issued.id}", headers: @auth
    assert_response :success
    record = body["sales_invoice"]
    routes = Rails.application.routes.url_helpers
    assert_equal 1, record["lines"].size
    assert_equal routes.pdf_administratio_sales_invoice_path(issued), record["pdf_path"]
    assert_equal({ "id" => issued.revenue_id, "name" => issued.revenue.name, "received" => false,
                   "url" => "/app/administration/revenues?record=#{issued.revenue_id}" }, record["revenue"])
    assert_equal 12_100, record["creditable_cents"]
    assert_equal({ "update" => false, "destroy" => false, "issue" => false, "credit_note" => true, "duplicate" => true,
                   "mark_sent" => true, "unmark_sent" => false, "deliver" => true, "refresh_delivery" => false }, record["actions"])

    draft = draft_invoice(contact: nil)
    get "/api/v1/administratio/sales_invoices/#{draft.id}", headers: @auth
    assert_equal [ %w[no_client], false ], [ body.dig("sales_invoice", "issue_blocker_codes"), body.dig("sales_invoice", "actions", "issue") ]

    get "/api/v1/administratio/sales_invoices/#{draft_invoice(hub: @other_hub, structure: Structure.default_for(@other_hub), contact: nil).id}", headers: @auth
    assert_response :not_found
  end

  test "émettre : bloquants nommés, puis le numéro ; rien ne part vers le client" do
    draft = draft_invoice(contact: nil)
    gesture(draft, "issue")
    assert_response :unprocessable_content
    assert_equal [ "not_issuable", %w[no_client] ], [ code, body.dig("error", "blockers") ]
    assert_nil draft.reload.number

    draft.update!(contact: @client)
    gesture(draft, "issue")
    assert_response :success
    assert_equal [ 39, "issued" ], body["sales_invoice"].values_at("number", "status")
    assert_nil draft.reload.sent_at, "émettre n'envoie rien"
  end

  test "le verrou d'exercice : une émission datée d'un exercice clôturé est refusée, aucun numéro n'est pris" do
    close_2025
    draft = draft_invoice(issue_date: Date.new(2025, 12, 20))
    get "/api/v1/administratio/sales_invoices/#{draft.id}", headers: @auth
    assert_includes body.dig("sales_invoice", "issue_blocker_codes"), "fiscal_year_closed"

    gesture(draft, "issue")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert_equal [ nil, "draft", 39 ], [ draft.reload.number, draft.status, @structure.reload.next_invoice_number ]

    issued = draft_invoice(issue_date: Date.new(2025, 6, 1))
    issued.update_columns(status: "issued", number: 12, issued_at: Time.current)
    get "/api/v1/administratio/sales_invoices", headers: @auth
    assert rows[issued.id]["fiscal_locked"]
    assert_not rows[draft.id]["fiscal_locked"]
  end

  test "marquer envoyée : codes nommés, la date, et la mention se retire" do
    draft = draft_invoice
    gesture(draft, "mark_sent")
    assert_equal "invoice_not_issued", code

    issued = draft_invoice.issue!(@user)
    gesture(issued, "mark_sent", sent_on: Date.current.iso8601)
    assert_response :success
    assert_equal "manual", body.dig("sales_invoice", "delivery_channel")
    gesture(issued, "mark_sent", sent_on: (Date.current + 1).iso8601)
    assert_equal "invalid_date", code
    gesture(issued, "unmark_sent")
    assert_response :success
    assert_nil issued.reload.sent_at

    sent = draft_invoice.issue!(@user)
    sent.update!(sent_at: Time.current, delivery_channel: "email", delivery_status: "delivered", delivery_address: "florence@exemple.org")
    gesture(sent, "mark_sent")
    assert_equal [ "already_sent", "email" ], [ code, body.dig("error", "delivery_channel") ]
    gesture(sent, "unmark_sent")
    assert_equal "not_manual", code
  end

  test "la note de crédit : un brouillon qui reprend la facture ; refus nommés" do
    draft = draft_invoice
    gesture(draft, "credit_note")
    assert_equal [ "not_creditable", "draft" ], [ code, body.dig("error", "reason") ]

    issued = draft_invoice.issue!(@user)
    gesture(issued, "credit_note")
    assert_response :created
    note = body["sales_invoice"]
    assert_equal [ "credit_note", "draft", issued.id ], note.values_at("kind", "status", "credited_invoice_id")

    gesture(SalesInvoice.find(note["id"]), "credit_note")
    assert_equal [ "not_creditable", "credit_note" ], [ code, body.dig("error", "reason") ]
  end

  test "la fiche dessine le panneau d'envoi v1 : qui, quand, e-mail direct ou Recommand, codes des bloquants" do
    issued = draft_invoice.issue!(@user)
    get "/api/v1/administratio/sales_invoices/#{issued.id}", headers: @auth
    record = body["sales_invoice"]
    assert_equal [ true, [], nil, nil ], record.values_at("direct_email", "send_blocker_codes", "sent_by", "delivery_checked_at")
    assert_equal [ true, false ], record["actions"].values_at("deliver", "refresh_delivery")

    checked = Time.zone.local(2026, 11, 30, 9, 0)
    issued.update_columns(sent_at: checked, sent_by_id: @user.id, delivery_channel: "peppol", recommand_document_id: "doc_exemple",
                         delivery_status: "pending", delivery_checked_at: checked)
    get "/api/v1/administratio/sales_invoices/#{issued.id}", headers: @auth
    record = body["sales_invoice"]
    assert_equal({ "id" => @user.id, "name" => @user.full_name }, record["sent_by"])
    assert_equal checked, Time.zone.parse(record["delivery_checked_at"])
    assert_equal true, record.dig("actions", "refresh_delivery")

    # Un particulier sans e-mail : rien ne part, le code le dit.
    without_email = draft_invoice(contact: @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Courriel",
                                                          street: "Rue 1", postal_code: "4000", city: "Liège", country: "BE")).issue!(@user)
    get "/api/v1/administratio/sales_invoices/#{without_email.id}", headers: @auth
    assert_equal [ [ "no_email" ], false ], [ body.dig("sales_invoice", "send_blocker_codes"), body.dig("sales_invoice", "actions", "deliver") ]

    # Une entreprise : Recommand, pas d'e-mail direct (sans configuration, le code le dit).
    company = @hub.contacts.create!(kind: "organisation", organisation_name: "Société Exemple", email: "compta@societe.exemple.org",
                                    vat_number: "BE0123456749", street: "Rue 2", postal_code: "5000", city: "Namur", country: "BE")
    pro = draft_invoice(contact: company).issue!(@user)
    get "/api/v1/administratio/sales_invoices/#{pro.id}", headers: @auth
    assert_equal false, body.dig("sales_invoice", "direct_email")
    assert_equal SalesInvoiceDelivery.new(pro).blocker_entries.map(&:first), body.dig("sales_invoice", "send_blocker_codes")

    # Un brouillon n'a pas de bloquant d'envoi à montrer, et ne s'envoie pas.
    get "/api/v1/administratio/sales_invoices/#{draft_invoice.id}", headers: @auth
    assert_equal [ [], false ], [ body.dig("sales_invoice", "send_blocker_codes"), body.dig("sales_invoice", "actions", "deliver") ]
  end

  test "un prix illisible : 422 montant_illisible, jamais 0 ; une émission datée avant la dernière : date_anterieure" do
    post "/api/v1/administratio/sales_invoices", headers: @auth, as: :json, params: {
      title: "Plants", structure_id: @structure.id, contact_id: @client.id,
      lines: [ { description: "Plants", quantity: 1, unit_price_euros: "1.234", vat_rate: "21" } ]
    }
    assert_response :unprocessable_content
    assert_equal "montant_illisible", code

    draft = draft_invoice
    patch "/api/v1/administratio/sales_invoices/#{draft.id}", headers: @auth, as: :json,
                                                               params: { lines: [ { id: draft.lines.first.id, unit_price_euros: "douze" } ] }
    assert_equal "montant_illisible", code
    assert_equal 10_000, draft.lines.first.reload.unit_price_cents

    patch "/api/v1/administratio/sales_invoices/#{draft.id}", headers: @auth, as: :json,
                                                               params: { lines: [ { id: draft.lines.first.id, unit_price_euros: "1 234,56" } ] }
    assert_response :success
    assert_equal 123_456, draft.lines.first.reload.unit_price_cents

    draft_invoice.issue!(@user, on: Date.new(2026, 11, 20))
    before = draft_invoice(issue_date: Date.new(2026, 11, 2))
    get "/api/v1/administratio/sales_invoices/#{before.id}", headers: @auth
    assert_includes body.dig("sales_invoice", "issue_blocker_codes"), "date_anterieure"
    gesture(before, "issue")
    assert_equal [ "not_issuable", %w[date_anterieure] ], [ code, body.dig("error", "blockers") ]
    assert_nil before.reload.number
  end

  test "émettre : date future refusée (date_future), et une recette refusée en route passe par render_invalid" do
    future = draft_invoice(issue_date: Date.current + 1)
    gesture(future, "issue")
    assert_equal [ "not_issuable", %w[date_future] ], [ code, body.dig("error", "blockers") ]

    draft = draft_invoice
    revenue = Revenue.new
    revenue.errors.add(:base, :fiscal_year_closed, label: "2026", structure: @structure.name)
    origin = SalesInvoice.instance_method(:record_revenue!)
    private = SalesInvoice.private_method_defined?(:record_revenue!)
    begin
      SalesInvoice.define_method(:record_revenue!) { raise ActiveRecord::RecordInvalid, revenue }
      gesture(draft, "issue")
    ensure
      SalesInvoice.define_method(:record_revenue!, origin)
      SalesInvoice.send(:private, :record_revenue!) if private
    end
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert_equal [ nil, "draft" ], [ draft.reload.number, draft.status ]
  end

  test "l'OpenAPI décrit le tableau, la fiche et les codes" do
    get "/api/v1/openapi.json"
    paths = response.parsed_body["paths"]
    assert_match(/issued_incl_vat_cents/, paths.dig("/administratio/sales_invoices", "get", "summary"))
    assert_match(/pdf_path/, paths.dig("/administratio/sales_invoices/{id}", "get", "summary"))
    assert_match(/send_blocker_codes.*direct_email/m, paths.dig("/administratio/sales_invoices/{id}", "get", "summary"))
    assert_match(/fiscal_year_closed/, paths.dig("/administratio/sales_invoices/{id}/issue", "post", "summary"))
    assert_match(/date_future/, paths.dig("/administratio/sales_invoices/{id}/issue", "post", "summary"))
    assert_match(/date_anterieure/, paths.dig("/administratio/sales_invoices/{id}/issue", "post", "summary"))
    assert_match(/montant_illisible/, paths.dig("/administratio/sales_invoices", "post", "summary"))
    assert_match(/already_sent/, paths.dig("/administratio/sales_invoices/{id}/mark_sent", "post", "summary"))
  end
end
