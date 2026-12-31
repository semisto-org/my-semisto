require "test_helper"

# v2 (A15) : le Comptoir d'Administratif en API, ses produits
# (`/api/v1/my/administration/products`) et ses ventes (`…/ventes`), jumeaux des
# écrans v1 `/administratio/products` et `/administratio/sales`. La liste, la
# cellule (liste blanche v1), le tiroir ; la TVA à la vente (une recette par
# taux, TTC exact) ; le verrou d'exercice clôturé ; des montants et des
# quantités qui ne se lisent pas sont refusés, jamais lus 0 ; la garde (grant
# `administratio` du hub courant), rien d'un autre hub.
class ApiMyAdministrationCounterSaleTest < ActionDispatch::IntegrationTest
  PRODUCTS = "/api/v1/my/administration/products".freeze
  SALES = "/api/v1/my/administration/sales".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
  end

  def product(name = "Pommier Reinette", price = "25,00", rate = "6", stock: 10, hub: @hub)
    hub.shop_products.create!(name: name, price_euros: price, vat_rate: rate, stock_quantity: stock, stock_kind: "owned", active: true)
  end

  def sale(*rows, date: Date.current, payment: "bank_card")
    @hub.shop_sales.create!(sold_at: date, payment_method: payment,
                            items_attributes: rows.map { |p, q| { shop_product_id: p.id, quantity: q } })
  end

  def close(year)
    @hub.fiscal_years.create!(structure: @asbl, starts_on: Date.new(year, 1, 1), ends_on: Date.new(year, 12, 31))
        .update_column(:status, "closed")
  end

  def write(verb, url, body = {})
    public_send(verb, url, params: body, as: :json, headers: SAME_ORIGIN)
    response.parsed_body
  end

  test "sans le grant administratio : 403 partout, rien d'écrit" do
    p = product
    s = sale([ p, 1 ])
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    [ PRODUCTS, SALES, "#{SALES}/#{s.id}", "#{SALES}/form" ].each do |url|
      get url
      assert_response :forbidden, url
    end
    write(:post, PRODUCTS, name: "X", price_euros: "1")
    assert_response :forbidden
    write(:patch, "#{PRODUCTS}/#{p.id}/field", field: "name", value: "Y")
    assert_response :forbidden
    write(:post, SALES, items_attributes: [ { shop_product_id: p.id, quantity: 1 } ], sold_at: Date.current, payment_method: "cash")
    assert_response :forbidden
    write(:delete, "#{SALES}/#{s.id}")
    assert_response :forbidden
    assert_equal "Pommier Reinette", p.reload.name
    assert @hub.shop_sales.exists?(s.id)
  end

  test "les produits : tout le catalogue, trié, stock et sa valeur en pied, colonnes de la personne" do
    product("Terreau 40 L", "8,50", "21", stock: 4)
    product("Pommier Reinette", "25,00", "6", stock: -2)
    get PRODUCTS
    assert_response :success
    body = response.parsed_body["administration_products"]
    assert_equal %w[Pommier\ Reinette Terreau\ 40\ L], body["rows"].map { _1["name"] }
    assert_equal({ "stock" => 2, "value" => 3400 }, body["totals"])
    assert_equal "products", body["columns"]["table"]
    assert_includes body["columns"]["hidden"], "value"
    assert_equal "21 %", body["rows"].last["vat_rate"]
    assert_equal "8,50", body["rows"].last["field_values"]["price_euros"]
    assert_equal %w[0 6 12 21 exempt intracom], body["options"]["rate"].map { _1["key"] }
    assert body["bar"].present?
  end

  test "un produit se crée et se corrige ; un prix ou un stock illisible est refusé, jamais lu 0" do
    body = write(:post, PRODUCTS, name: "Sécateur", price_euros: "1 234,56", vat_rate: "21", stock_quantity: "3")
    assert_response :created
    p = @hub.shop_products.find(body["product"]["id"])
    assert_equal 123_456, p.price_cents

    body = write(:patch, "#{PRODUCTS}/#{p.id}", price_euros: "12.345,67")
    assert_response :success
    assert_equal 1_234_567, p.reload.price_cents

    body = write(:patch, "#{PRODUCTS}/#{p.id}", price_euros: "douze")
    assert_response :unprocessable_content
    assert_equal "invalid", body["error"]["code"]
    assert body["error"]["fields"].key?("price_euros")
    assert_equal 1_234_567, p.reload.price_cents

    body = write(:post, PRODUCTS, name: "Bêche", price_euros: "10", vat_rate: "21", stock_quantity: "2,5")
    assert_response :unprocessable_content
    assert body["error"]["fields"].key?("stock_quantity")
    assert_not @hub.shop_products.exists?(name: "Bêche")
  end

  test "la TVA d'un produit est un taux du hub" do
    body = write(:post, PRODUCTS, name: "Bêche", price_euros: "10", vat_rate: "19")
    assert_response :unprocessable_content
    assert body["error"]["fields"].key?("vat_rate")
  end

  test "la cellule d'un produit : la liste blanche v1, le stock en entier, le prix lisible" do
    p = product
    body = write(:patch, "#{PRODUCTS}/#{p.id}/field", field: "price_euros", value: "30,50")
    assert_response :success
    assert_equal 3050, body["row"]["price"]
    body = write(:patch, "#{PRODUCTS}/#{p.id}/field", field: "stock_quantity", value: "1,5")
    assert_response :unprocessable_content
    assert_equal "stock_quantity", body["error"]["field"]
    assert_match "Stock", body["error"]["messages"].first
    assert_equal 10, p.reload.stock_quantity
    body = write(:patch, "#{PRODUCTS}/#{p.id}/field", field: "active", value: "false")
    assert_response :success
    assert_equal false, body["row"]["active"]
    write(:patch, "#{PRODUCTS}/#{p.id}/field", field: "description", value: "Hors liste")
    assert_response :unprocessable_content
    write(:patch, "#{PRODUCTS}/#{p.id}/field", field: "price_euros", value: "abc")
    assert_response :unprocessable_content
    assert_equal 3050, p.reload.price_cents
  end

  test "supprimer un produit vendu : ses lignes de vente gardent son nom et son prix" do
    sold = product
    s = sale([ sold, 1 ])
    write(:delete, "#{PRODUCTS}/#{sold.id}")
    assert_response :no_content
    row = s.items.reload.first
    assert_nil row.shop_product_id
    assert_equal [ "Pommier Reinette", 2500 ], [ row.product_name, row.unit_price_cents ]
  end

  test "une vente saisie : une recette par taux, TTC exact, le stock baisse, la fiche ventile la TVA" do
    tree = product("Pommier", "25,00", "6", stock: 10)
    tool = product("Sécateur", "30,25", "21", stock: 5)
    body = write(:post, SALES, items_attributes: [ { shop_product_id: tree.id, quantity: "2" }, { shop_product_id: tool.id, quantity: "1" } ],
                                  sold_at: Date.current.iso8601, payment_method: "cash", purchaser: "comptoir", customer_label: "Marché",
                                  note: "Retrait au marché de samedi")
    assert_response :created
    record = body["sale"]
    assert_equal "Retrait au marché de samedi", record["note"], "la note de la v1 (sales/new) se saisit avec la vente"
    assert_equal 8025, record["total_cents"]
    assert_equal [ "6 %", "21 %" ], record["allocation"].map { _1["rate"] }
    six = record["allocation"].first
    assert_equal 5000, six["ttc_cents"]
    assert_equal 5000, six["ht_cents"] + six["vat_cents"]
    assert_equal 2, record["revenues"].size
    assert_equal [ 5000, 3025 ], record["revenues"].map { _1["total_cents"] }
    assert_equal 8, tree.reload.stock_quantity
    assert_equal "Vente comptoir · Marché", record["purchaser"]["name"]
  end

  test "une quantité illisible est refusée, pas lue 1 ni ignorée" do
    p = product
    body = write(:post, SALES, items_attributes: [ { shop_product_id: p.id, quantity: "1,5" } ], sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :unprocessable_content
    assert_equal "invalid", body["error"]["code"]
    write(:post, SALES, items_attributes: [ { shop_product_id: p.id, quantity: "deux" } ], sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :unprocessable_content
    assert_equal 0, @hub.shop_sales.count
    assert_equal 10, p.reload.stock_quantity
  end

  test "la liste des ventes : l'exercice de la barre, total en pied, colonnes" do
    p = product
    sale([ p, 1 ], date: Date.new(Date.current.year, 1, 15))
    sale([ p, 2 ], date: Date.new(Date.current.year - 1, 6, 1))
    get SALES, params: { fiscal_year: Date.current.year }
    body = response.parsed_body["administration_sales"]
    assert_equal 1, body["rows"].size
    assert_equal 2500, body["totals"]["total"]
    assert_equal "sales", body["columns"]["table"]
    assert_equal "1× Pommier Reinette", body["rows"].first["articles"]
    get SALES, params: { fiscal_year: "all" }
    assert_equal 2, response.parsed_body["administration_sales"]["rows"].size
  end

  test "la correction : le prix tapé avec ses milliers, la recette suit ; illisible, 422 et rien ne bouge" do
    p = product
    s = sale([ p, 1 ])
    item = s.items.first
    body = write(:patch, "#{SALES}/#{s.id}", items_attributes: [ { id: item.id, unit_price_euros: "1.250,00", quantity: "1", vat_rate: "6", product_name: "Pommier" } ])
    assert_response :success
    assert_equal 125_000, body["sale"]["total_cents"]
    assert_equal 125_000, s.revenues.reload.first.total_incl_vat_cents
    body = write(:patch, "#{SALES}/#{s.id}", items_attributes: [ { id: item.id, unit_price_euros: "abc" } ])
    assert_response :unprocessable_content
    # Le refus nomme le champ en français, pas « Items unit price euros ».
    assert_match(/\ALe prix TVAC /, body["error"]["messages"].first)
    assert_equal 125_000, s.reload.total_cents
  end

  test "les lignes en hash indexé (formulaire) se lisent comme une liste, jamais une 500" do
    p = product
    write(:post, SALES, items_attributes: { "0" => { shop_product_id: p.id, quantity: "2" } }, sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :created
    assert_equal 8, p.reload.stock_quantity
    write(:post, SALES, items_attributes: { "0" => { shop_product_id: p.id, quantity: "1,5" } }, sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :unprocessable_content
    s = @hub.shop_sales.last
    item = s.items.first
    body = write(:patch, "#{SALES}/#{s.id}", items_attributes: { "0" => { id: item.id, unit_price_euros: "30,00", quantity: "2", vat_rate: "6", product_name: "Pommier" } })
    assert_response :success
    assert_equal 6000, body["sale"]["total_cents"]
  end

  test "un exercice clôturé fige la vente : correction, cellule et suppression refusées" do
    p = product
    s = sale([ p, 1 ], date: Date.new(2024, 5, 2))
    close(2024)
    get SALES, params: { fiscal_year: 2024 }
    row = response.parsed_body["administration_sales"]["rows"].first
    assert_match "clôturé", row["frozen"]
    body = write(:patch, "#{SALES}/#{s.id}/field", field: "note", value: "Après coup")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", body["error"]["code"]
    body = write(:patch, "#{SALES}/#{s.id}", payment_method: "cash")
    assert_equal "fiscal_year_closed", body["error"]["code"]
    body = write(:delete, "#{SALES}/#{s.id}")
    assert_equal "fiscal_year_closed", body["error"]["code"]
    get "#{SALES}/#{s.id}"
    assert_match "clôturé", response.parsed_body["sale"]["closed_fiscal_year"]
    assert_equal "bank_card", s.reload.payment_method
  end

  test "une vente ne se saisit pas dans un exercice clôturé" do
    p = product
    close(2024)
    body = write(:post, SALES, items_attributes: [ { shop_product_id: p.id, quantity: 1 } ], sold_at: "2024-03-01", payment_method: "cash")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", body["error"]["code"]
    assert_equal 0, @hub.shop_sales.count
    assert_equal 10, p.reload.stock_quantity
  end

  test "la cellule d'une vente : date, paiement, note ; la date se lit en ISO ; hors liste refusé" do
    p = product
    s = sale([ p, 1 ])
    body = write(:patch, "#{SALES}/#{s.id}/field", field: "payment_method", value: "cash")
    assert_response :success
    assert_equal "Espèces", body["row"]["payment_method"]
    assert_equal "cash", s.revenues.reload.first.payment_method
    write(:patch, "#{SALES}/#{s.id}/field", field: "sold_at", value: "31/12/2026")
    assert_response :unprocessable_content
    write(:patch, "#{SALES}/#{s.id}/field", field: "total_cents", value: "1")
    assert_response :unprocessable_content
  end

  test "supprimer une vente rend le stock et retire ses recettes" do
    p = product
    s = sale([ p, 3 ])
    assert_equal 7, p.reload.stock_quantity
    write(:delete, "#{SALES}/#{s.id}")
    assert_response :no_content
    assert_equal 10, p.reload.stock_quantity
    assert_not Revenue.exists?(shop_sale_id: s.id)
  end

  test "isolation : un produit, une vente ou un contact d'un autre hub est un 404" do
    elsewhere = hubs(:catalunya)
    foreign = product("Ailleurs", hub: elsewhere)
    write(:patch, "#{PRODUCTS}/#{foreign.id}", name: "Pris")
    assert_response :not_found
    write(:post, SALES, items_attributes: [ { shop_product_id: foreign.id, quantity: 1 } ], sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :not_found
    contact = elsewhere.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    p = product
    write(:post, SALES, items_attributes: [ { shop_product_id: p.id, quantity: 1 } ], sold_at: Date.current.iso8601, payment_method: "cash", contact_id: contact.id)
    assert_response :not_found
    assert_equal "Ailleurs", foreign.reload.name
    assert_equal 0, @hub.shop_sales.count
  end

  test "la fiche d'une vente : articles, ventilation par taux, recette liée, acheteur (contact avec sa fiche, ou vente comptoir)" do
    p = product("Pommier Reinette", "40,00", "6", stock: 10)
    contact = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Lambert")
    passant = sale([ p, 2 ])
    passant.update!(customer_label: "Passant")
    linked = sale([ p, 1 ])
    linked.update!(contact: contact)

    get "#{SALES}/#{passant.id}"
    record = response.parsed_body["sale"]
    assert_match "Pommier Reinette", record["articles"]
    assert_equal [ "Pommier Reinette" ], record["rows"].map { _1["product"] }
    assert_equal [ "6 %" ], record["allocation"].map { _1["rate"] }
    assert_equal [ passant.revenues.sole.id ], record["revenues"].map { _1["id"] }
    assert_equal({ "contact" => false, "name" => "Vente comptoir · Passant", "url" => nil }, record["purchaser"])
    assert_equal true, record.dig("deletion", "possible")
    assert_nil record["closed_fiscal_year"]

    get "#{SALES}/#{linked.id}"
    buyer = response.parsed_body.dig("sale", "purchaser")
    assert_equal true, buyer["contact"]
    assert_equal "/app/administration/suppliers?contact=#{contact.id}", buyer["url"]
    assert_match(/lambert/i, buyer["name"])

    get SALES
    rows = response.parsed_body.dig("administration_sales", "rows")
    assert_equal 2, rows.size
    assert_equal 1, rows.count { _1.dig("buyer", "contact") }, "un acheteur contact, une vente comptoir"
  end

  test "la barre mène aux écrans v2 du comptoir" do
    get PRODUCTS
    entries = response.parsed_body["administration_products"]["bar"]["groups"].flat_map { _1["entries"] }
    assert_match %r{\A/app/administration/products\?}, entries.find { _1["key"] == "products" }["url"]
    assert_match %r{\A/app/administration/sales\?}, entries.find { _1["key"] == "sales" }["url"]
  end
end
