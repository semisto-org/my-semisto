require "test_helper"

# v2 (A15) : le Comptoir d'Administratif en API, ses produits
# (`/api/v1/my/administration/products`) et ses ventes (`…/ventes`), jumeaux des
# écrans v1 `/administratio/products` et `/administratio/sales`. La liste, la
# cellule (liste blanche v1), le tiroir ; la TVA à la vente (une recette par
# taux, TTC exact) ; le verrou d'exercice clôturé ; des montants et des
# quantités qui ne se lisent pas sont refusés, jamais lus 0 ; la garde (grant
# `administratio` du hub courant), rien d'un autre hub.
class ApiMyAdministratifComptoirTest < ActionDispatch::IntegrationTest
  PRODUITS = "/api/v1/my/administration/products".freeze
  VENTES = "/api/v1/my/administration/sales".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
  end

  def produit(nom = "Pommier Reinette", prix = "25,00", taux = "6", stock: 10, hub: @hub)
    hub.shop_products.create!(name: nom, price_euros: prix, vat_rate: taux, stock_quantity: stock, stock_kind: "owned", active: true)
  end

  def vente(*lignes, date: Date.current, paiement: "bank_card")
    @hub.shop_sales.create!(sold_at: date, payment_method: paiement,
                            items_attributes: lignes.map { |p, q| { shop_product_id: p.id, quantity: q } })
  end

  def cloturer(annee)
    @hub.fiscal_years.create!(structure: @asbl, starts_on: Date.new(annee, 1, 1), ends_on: Date.new(annee, 12, 31))
        .update_column(:status, "closed")
  end

  def ecrire(verbe, url, corps = {})
    public_send(verbe, url, params: corps, as: :json, headers: MEME_ORIGINE)
    response.parsed_body
  end

  test "sans le grant administratio : 403 partout, rien d'écrit" do
    p = produit
    s = vente([ p, 1 ])
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    [ PRODUITS, VENTES, "#{VENTES}/#{s.id}", "#{VENTES}/form" ].each do |url|
      get url
      assert_response :forbidden, url
    end
    ecrire(:post, PRODUITS, name: "X", price_euros: "1")
    assert_response :forbidden
    ecrire(:patch, "#{PRODUITS}/#{p.id}/field", field: "name", value: "Y")
    assert_response :forbidden
    ecrire(:post, VENTES, items_attributes: [ { shop_product_id: p.id, quantity: 1 } ], sold_at: Date.current, payment_method: "cash")
    assert_response :forbidden
    ecrire(:delete, "#{VENTES}/#{s.id}")
    assert_response :forbidden
    assert_equal "Pommier Reinette", p.reload.name
    assert @hub.shop_sales.exists?(s.id)
  end

  test "les produits : tout le catalogue, trié, stock et sa valeur en pied, colonnes de la personne" do
    produit("Terreau 40 L", "8,50", "21", stock: 4)
    produit("Pommier Reinette", "25,00", "6", stock: -2)
    get PRODUITS
    assert_response :success
    corps = response.parsed_body["administratif_produits"]
    assert_equal %w[Pommier\ Reinette Terreau\ 40\ L], corps["lignes"].map { _1["name"] }
    assert_equal({ "stock" => 2, "value" => 3400 }, corps["totaux"])
    assert_equal "products", corps["colonnes"]["table"]
    assert_includes corps["colonnes"]["masquees"], "value"
    assert_equal "21 %", corps["lignes"].last["vat_rate"]
    assert_equal "8,50", corps["lignes"].last["valeurs"]["price_euros"]
    assert_equal %w[0 6 12 21 exempt intracom], corps["options"]["taux"].map { _1["cle"] }
    assert corps["barre"].present?
  end

  test "un produit se crée et se corrige ; un prix ou un stock illisible est refusé, jamais lu 0" do
    corps = ecrire(:post, PRODUITS, name: "Sécateur", price_euros: "1 234,56", vat_rate: "21", stock_quantity: "3")
    assert_response :created
    p = @hub.shop_products.find(corps["produit"]["id"])
    assert_equal 123_456, p.price_cents

    corps = ecrire(:patch, "#{PRODUITS}/#{p.id}", price_euros: "12.345,67")
    assert_response :success
    assert_equal 1_234_567, p.reload.price_cents

    corps = ecrire(:patch, "#{PRODUITS}/#{p.id}", price_euros: "douze")
    assert_response :unprocessable_content
    assert_equal "invalid", corps["error"]["code"]
    assert corps["error"]["champs"].key?("price_euros")
    assert_equal 1_234_567, p.reload.price_cents

    corps = ecrire(:post, PRODUITS, name: "Bêche", price_euros: "10", vat_rate: "21", stock_quantity: "2,5")
    assert_response :unprocessable_content
    assert corps["error"]["champs"].key?("stock_quantity")
    assert_not @hub.shop_products.exists?(name: "Bêche")
  end

  test "la TVA d'un produit est un taux du hub" do
    corps = ecrire(:post, PRODUITS, name: "Bêche", price_euros: "10", vat_rate: "19")
    assert_response :unprocessable_content
    assert corps["error"]["champs"].key?("vat_rate")
  end

  test "la cellule d'un produit : la liste blanche v1, le stock en entier, le prix lisible" do
    p = produit
    corps = ecrire(:patch, "#{PRODUITS}/#{p.id}/field", field: "price_euros", value: "30,50")
    assert_response :success
    assert_equal 3050, corps["ligne"]["price"]
    corps = ecrire(:patch, "#{PRODUITS}/#{p.id}/field", field: "stock_quantity", value: "1,5")
    assert_response :unprocessable_content
    assert_equal "stock_quantity", corps["error"]["field"]
    assert_match "Stock", corps["error"]["messages"].first
    assert_equal 10, p.reload.stock_quantity
    corps = ecrire(:patch, "#{PRODUITS}/#{p.id}/field", field: "active", value: "false")
    assert_response :success
    assert_equal false, corps["ligne"]["active"]
    ecrire(:patch, "#{PRODUITS}/#{p.id}/field", field: "description", value: "Hors liste")
    assert_response :unprocessable_content
    ecrire(:patch, "#{PRODUITS}/#{p.id}/field", field: "price_euros", value: "abc")
    assert_response :unprocessable_content
    assert_equal 3050, p.reload.price_cents
  end

  test "supprimer un produit vendu : ses lignes de vente gardent son nom et son prix" do
    vendu = produit
    s = vente([ vendu, 1 ])
    ecrire(:delete, "#{PRODUITS}/#{vendu.id}")
    assert_response :no_content
    ligne = s.items.reload.first
    assert_nil ligne.shop_product_id
    assert_equal [ "Pommier Reinette", 2500 ], [ ligne.product_name, ligne.unit_price_cents ]
  end

  test "une vente saisie : une recette par taux, TTC exact, le stock baisse, la fiche ventile la TVA" do
    arbre = produit("Pommier", "25,00", "6", stock: 10)
    outil = produit("Sécateur", "30,25", "21", stock: 5)
    corps = ecrire(:post, VENTES, items_attributes: [ { shop_product_id: arbre.id, quantity: "2" }, { shop_product_id: outil.id, quantity: "1" } ],
                                  sold_at: Date.current.iso8601, payment_method: "cash", acheteur: "comptoir", customer_label: "Marché",
                                  note: "Retrait au marché de samedi")
    assert_response :created
    fiche = corps["vente"]
    assert_equal "Retrait au marché de samedi", fiche["note"], "la note de la v1 (sales/new) se saisit avec la vente"
    assert_equal 8025, fiche["total_cents"]
    assert_equal [ "6 %", "21 %" ], fiche["ventilation"].map { _1["taux"] }
    six = fiche["ventilation"].first
    assert_equal 5000, six["ttc_cents"]
    assert_equal 5000, six["ht_cents"] + six["tva_cents"]
    assert_equal 2, fiche["recettes"].size
    assert_equal [ 5000, 3025 ], fiche["recettes"].map { _1["total_cents"] }
    assert_equal 8, arbre.reload.stock_quantity
    assert_equal "Vente comptoir · Marché", fiche["acheteur"]["nom"]
  end

  test "une quantité illisible est refusée, pas lue 1 ni ignorée" do
    p = produit
    corps = ecrire(:post, VENTES, items_attributes: [ { shop_product_id: p.id, quantity: "1,5" } ], sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :unprocessable_content
    assert_equal "invalid", corps["error"]["code"]
    ecrire(:post, VENTES, items_attributes: [ { shop_product_id: p.id, quantity: "deux" } ], sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :unprocessable_content
    assert_equal 0, @hub.shop_sales.count
    assert_equal 10, p.reload.stock_quantity
  end

  test "la liste des ventes : l'exercice de la barre, total en pied, colonnes" do
    p = produit
    vente([ p, 1 ], date: Date.new(Date.current.year, 1, 15))
    vente([ p, 2 ], date: Date.new(Date.current.year - 1, 6, 1))
    get VENTES, params: { fiscal_year: Date.current.year }
    corps = response.parsed_body["administratif_ventes"]
    assert_equal 1, corps["lignes"].size
    assert_equal 2500, corps["totaux"]["total"]
    assert_equal "sales", corps["colonnes"]["table"]
    assert_equal "1× Pommier Reinette", corps["lignes"].first["articles"]
    get VENTES, params: { fiscal_year: "tous" }
    assert_equal 2, response.parsed_body["administratif_ventes"]["lignes"].size
  end

  test "la correction : le prix tapé avec ses milliers, la recette suit ; illisible, 422 et rien ne bouge" do
    p = produit
    s = vente([ p, 1 ])
    item = s.items.first
    corps = ecrire(:patch, "#{VENTES}/#{s.id}", items_attributes: [ { id: item.id, unit_price_euros: "1.250,00", quantity: "1", vat_rate: "6", product_name: "Pommier" } ])
    assert_response :success
    assert_equal 125_000, corps["vente"]["total_cents"]
    assert_equal 125_000, s.revenues.reload.first.total_incl_vat_cents
    corps = ecrire(:patch, "#{VENTES}/#{s.id}", items_attributes: [ { id: item.id, unit_price_euros: "abc" } ])
    assert_response :unprocessable_content
    # Le refus nomme le champ en français, pas « Items unit price euros ».
    assert_match(/\ALe prix TVAC /, corps["error"]["messages"].first)
    assert_equal 125_000, s.reload.total_cents
  end

  test "les lignes en hash indexé (formulaire) se lisent comme une liste, jamais une 500" do
    p = produit
    ecrire(:post, VENTES, items_attributes: { "0" => { shop_product_id: p.id, quantity: "2" } }, sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :created
    assert_equal 8, p.reload.stock_quantity
    ecrire(:post, VENTES, items_attributes: { "0" => { shop_product_id: p.id, quantity: "1,5" } }, sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :unprocessable_content
    s = @hub.shop_sales.last
    item = s.items.first
    corps = ecrire(:patch, "#{VENTES}/#{s.id}", items_attributes: { "0" => { id: item.id, unit_price_euros: "30,00", quantity: "2", vat_rate: "6", product_name: "Pommier" } })
    assert_response :success
    assert_equal 6000, corps["vente"]["total_cents"]
  end

  test "un exercice clôturé fige la vente : correction, cellule et suppression refusées" do
    p = produit
    s = vente([ p, 1 ], date: Date.new(2024, 5, 2))
    cloturer(2024)
    get VENTES, params: { fiscal_year: 2024 }
    ligne = response.parsed_body["administratif_ventes"]["lignes"].first
    assert_match "clôturé", ligne["figee"]
    corps = ecrire(:patch, "#{VENTES}/#{s.id}/field", field: "note", value: "Après coup")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", corps["error"]["code"]
    corps = ecrire(:patch, "#{VENTES}/#{s.id}", payment_method: "cash")
    assert_equal "fiscal_year_closed", corps["error"]["code"]
    corps = ecrire(:delete, "#{VENTES}/#{s.id}")
    assert_equal "fiscal_year_closed", corps["error"]["code"]
    get "#{VENTES}/#{s.id}"
    assert_match "clôturé", response.parsed_body["vente"]["exercice_cloture"]
    assert_equal "bank_card", s.reload.payment_method
  end

  test "une vente ne se saisit pas dans un exercice clôturé" do
    p = produit
    cloturer(2024)
    corps = ecrire(:post, VENTES, items_attributes: [ { shop_product_id: p.id, quantity: 1 } ], sold_at: "2024-03-01", payment_method: "cash")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", corps["error"]["code"]
    assert_equal 0, @hub.shop_sales.count
    assert_equal 10, p.reload.stock_quantity
  end

  test "la cellule d'une vente : date, paiement, note ; la date se lit en ISO ; hors liste refusé" do
    p = produit
    s = vente([ p, 1 ])
    corps = ecrire(:patch, "#{VENTES}/#{s.id}/field", field: "payment_method", value: "cash")
    assert_response :success
    assert_equal "Espèces", corps["ligne"]["payment_method"]
    assert_equal "cash", s.revenues.reload.first.payment_method
    ecrire(:patch, "#{VENTES}/#{s.id}/field", field: "sold_at", value: "31/12/2026")
    assert_response :unprocessable_content
    ecrire(:patch, "#{VENTES}/#{s.id}/field", field: "total_cents", value: "1")
    assert_response :unprocessable_content
  end

  test "supprimer une vente rend le stock et retire ses recettes" do
    p = produit
    s = vente([ p, 3 ])
    assert_equal 7, p.reload.stock_quantity
    ecrire(:delete, "#{VENTES}/#{s.id}")
    assert_response :no_content
    assert_equal 10, p.reload.stock_quantity
    assert_not Revenue.exists?(shop_sale_id: s.id)
  end

  test "isolation : un produit, une vente ou un contact d'un autre hub est un 404" do
    ailleurs = hubs(:catalunya)
    etranger = produit("Ailleurs", hub: ailleurs)
    ecrire(:patch, "#{PRODUITS}/#{etranger.id}", name: "Pris")
    assert_response :not_found
    ecrire(:post, VENTES, items_attributes: [ { shop_product_id: etranger.id, quantity: 1 } ], sold_at: Date.current.iso8601, payment_method: "cash")
    assert_response :not_found
    contact = ailleurs.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    p = produit
    ecrire(:post, VENTES, items_attributes: [ { shop_product_id: p.id, quantity: 1 } ], sold_at: Date.current.iso8601, payment_method: "cash", contact_id: contact.id)
    assert_response :not_found
    assert_equal "Ailleurs", etranger.reload.name
    assert_equal 0, @hub.shop_sales.count
  end

  test "la fiche d'une vente : articles, ventilation par taux, recette liée, acheteur (contact avec sa fiche, ou vente comptoir)" do
    p = produit("Pommier Reinette", "40,00", "6", stock: 10)
    contact = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Lambert")
    passant = vente([ p, 2 ])
    passant.update!(customer_label: "Passant")
    lie = vente([ p, 1 ])
    lie.update!(contact: contact)

    get "#{VENTES}/#{passant.id}"
    fiche = response.parsed_body["vente"]
    assert_match "Pommier Reinette", fiche["articles"]
    assert_equal [ "Pommier Reinette" ], fiche["lignes"].map { _1["produit"] }
    assert_equal [ "6 %" ], fiche["ventilation"].map { _1["taux"] }
    assert_equal [ passant.revenues.sole.id ], fiche["recettes"].map { _1["id"] }
    assert_equal({ "contact" => false, "nom" => "Vente comptoir · Passant", "url" => nil }, fiche["acheteur"])
    assert_equal true, fiche.dig("suppression", "possible")
    assert_nil fiche["exercice_cloture"]

    get "#{VENTES}/#{lie.id}"
    acheteur = response.parsed_body.dig("vente", "acheteur")
    assert_equal true, acheteur["contact"]
    assert_equal "/app/administration/suppliers?contact=#{contact.id}", acheteur["url"]
    assert_match(/lambert/i, acheteur["nom"])

    get VENTES
    lignes = response.parsed_body.dig("administratif_ventes", "lignes")
    assert_equal 2, lignes.size
    assert_equal 1, lignes.count { _1.dig("buyer", "contact") }, "un acheteur contact, une vente comptoir"
  end

  test "la barre mène aux écrans v2 du comptoir" do
    get PRODUITS
    entrees = response.parsed_body["administratif_produits"]["barre"]["groupes"].flat_map { _1["entrees"] }
    assert_match %r{\A/app/administration/products\?}, entrees.find { _1["cle"] == "products" }["url"]
    assert_match %r{\A/app/administration/sales\?}, entrees.find { _1["cle"] == "sales" }["url"]
  end
end
