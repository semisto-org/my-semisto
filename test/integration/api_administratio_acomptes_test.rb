require "test_helper"

# 2026-12-02 : l'acompte déduit en API, jumeau du panneau « Déduire un acompte »
# de l'écran. La liste des recettes déductibles d'un client (dans le hub), puis
# une ligne `kind: "advance"` posée dans un brouillon, relue avec
# `advance_revenue_id`. Rien ne part vers l'extérieur.
class ApiAdministratioAcomptesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = structures(:semisto_asbl)
    @client = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Exemple", email: "camille@exemple.org",
                                    street: "Rue des Saules 4", postal_code: "4000", city: "Liège", country: "BE")
  end

  def acompte(**attrs)
    @hub.revenues.create!({ name: "Acompte conception (exemple)", category: "Prestations de services", structure: @structure,
                            contact: @client, date: Date.new(2026, 3, 14), status: "received", vat_rate: "21",
                            amount_excl_vat_cents: 50_000, vat_cents: 10_500, total_incl_vat_cents: 60_500,
                            preserve_totals: true }.merge(attrs))
  end

  test "sans le scope administratio : 403" do
    projecto = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/sales_invoices/advances", params: { contact_id: @client.id },
                                                          headers: { "Authorization" => "Bearer #{projecto.raw_token}" }
    assert_response :forbidden
  end

  test "les acomptes d'un client : ses recettes, avec leurs lignes prêtes à poser" do
    revenue = acompte
    acompte(status: "draft", name: "Brouillon")

    get "/api/v1/administratio/sales_invoices/advances", params: { contact_id: @client.id }, headers: @auth
    assert_response :success
    list = response.parsed_body["advances"]
    assert_equal [ revenue.id ], list.map { _1["id"] }
    assert_equal 60_500, list.first["total_incl_vat_cents"]
    assert_equal "2026-03-14", list.first["date"]
    line = list.first["lines"].sole
    assert_equal [ "advance", 50_000, "21", revenue.id ], line.values_at("kind", "unit_price_cents", "vat_rate", "advance_revenue_id")

    get "/api/v1/administratio/sales_invoices/advances", params: { contact_id: @client.id, prices_include_vat: true }, headers: @auth
    assert_equal 60_500, response.parsed_body["advances"].first["lines"].sole["unit_price_cents"]

    get "/api/v1/administratio/sales_invoices/advances", headers: @auth
    assert_equal [], response.parsed_body["advances"]
  end

  test "un client d'un autre hub ne livre rien" do
    foreign = @other_hub.contacts.create!(kind: "person", first_name: "Autre", last_name: "Hub", email: "autre@exemple.org")
    @other_hub.revenues.create!(name: "Ailleurs", category: "Prestations de services", contact: foreign, status: "received",
                                structure: @other_hub.structures.first || @structure, vat_rate: "21",
                                amount_excl_vat_cents: 1_000, vat_cents: 210, total_incl_vat_cents: 1_210, preserve_totals: true)

    get "/api/v1/administratio/sales_invoices/advances", params: { contact_id: foreign.id }, headers: @auth
    assert_response :success
    assert_equal [], response.parsed_body["advances"]
  end

  test "une ligne d'acompte posée dans un brouillon se relit, se retranche, et bloque l'émission tant que la base est négative" do
    revenue = acompte
    post "/api/v1/administratio/sales_invoices", headers: @auth, as: :json, params: {
      title: "Solde de la conception", structure_id: @structure.id, contact_id: @client.id,
      lines: [ { description: "Conception", quantity: 1, unit_price_cents: 40_000, vat_rate: "21", position: 1 },
               { kind: "advance", description: "Acompte déjà facturé", quantity: 1, unit_price_cents: 50_000, vat_rate: "21",
                 advance_revenue_id: revenue.id, position: 2 } ]
    }
    assert_response :created, response.body
    corps = response.parsed_body["sales_invoice"]
    ligne = corps["lines"].find { _1["kind"] == "advance" }
    assert_equal revenue.id, ligne["advance_revenue_id"]
    assert_equal(-50_000, ligne["amount_excl_vat_cents"])
    assert_equal(-10_000, corps["amount_excl_vat_cents"])
    assert_includes corps["issue_blockers"], I18n.t("administratio.sales_invoices.blockers.advance_exceeds")

    post "/api/v1/administratio/sales_invoices/#{corps['id']}/issue", headers: @auth
    assert_response :unprocessable_content
    assert_equal "not_issuable", response.parsed_body.dig("error", "code")
  end

  test "une recette d'un autre hub ne s'accroche pas comme acompte" do
    foreign = @other_hub.revenues.create!(name: "Ailleurs", category: "Prestations de services", status: "received",
                                          structure: @other_hub.structures.first || @structure, vat_rate: "21",
                                          amount_excl_vat_cents: 1_000, vat_cents: 210, total_incl_vat_cents: 1_210, preserve_totals: true)
    post "/api/v1/administratio/sales_invoices", headers: @auth, as: :json, params: {
      title: "Solde", structure_id: @structure.id, contact_id: @client.id,
      lines: [ { kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 1_000, vat_rate: "21", advance_revenue_id: foreign.id } ]
    }
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
  end

  test "une recette inconnue : 422 invalid, comme celle d'un autre hub (pas d'oracle d'existence)" do
    post "/api/v1/administratio/sales_invoices", headers: @auth, as: :json, params: {
      title: "Solde", structure_id: @structure.id, contact_id: @client.id,
      lines: [ { kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 1_000, vat_rate: "21",
                 advance_revenue_id: Revenue.maximum(:id).to_i + 1000 } ]
    }
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
  end

  test "un acompte entièrement déduit par une facture émise ne se propose plus" do
    revenue = acompte
    facture = @hub.sales_invoices.create!(title: "Solde", structure: @structure, contact: @client,
                                          lines_attributes: [ { description: "Conception", quantity: 1, unit_price_cents: 80_000, vat_rate: "21" },
                                                              SalesInvoice.advance_lines_for(revenue).first ])
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue 1\n5000 Namur")
    facture.issue!(@user)
    get "/api/v1/administratio/sales_invoices/advances", params: { contact_id: @client.id }, headers: @auth
    assert_equal [], response.parsed_body["advances"], "ni l'acompte déduit, ni la recette de la facture de solde"
  end

  test "les bloquants d'acompte ont leurs codes nommés : advance_exceeds, advance_already_deducted" do
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue 1\n5000 Namur")
    revenue = acompte
    premiere = @hub.sales_invoices.create!(title: "Solde", structure: @structure, contact: @client,
                                           lines_attributes: [ { description: "Conception", quantity: 1, unit_price_cents: 80_000, vat_rate: "21" },
                                                               SalesInvoice.advance_lines_for(revenue).first ])
    premiere.issue!(@user)

    seconde = @hub.sales_invoices.create!(title: "Autre solde", structure: @structure, contact: @client,
                                          lines_attributes: [ { description: "Suivi", quantity: 1, unit_price_cents: 30_000, vat_rate: "21" },
                                                              { kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 50_000,
                                                                vat_rate: "21", advance_revenue_id: revenue.id } ])
    get "/api/v1/administratio/sales_invoices/#{seconde.id}", headers: @auth
    assert_equal %w[advance_exceeds advance_already_deducted], response.parsed_body.dig("sales_invoice", "issue_blocker_codes") & %w[advance_exceeds advance_already_deducted]
    post "/api/v1/administratio/sales_invoices/#{seconde.id}/issue", headers: @auth
    assert_response :unprocessable_content
    assert_equal "not_issuable", response.parsed_body.dig("error", "code")
    assert_includes response.parsed_body.dig("error", "blockers"), "advance_already_deducted"
  end
end
