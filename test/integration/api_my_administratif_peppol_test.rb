require "test_helper"

# v2 (A11) : les factures d'achat Peppol à traiter (`/api/v1/my/administratif/peppol`),
# pour l'écran React `/app/administration/peppol`. Mêmes vues, mêmes propositions
# et mêmes gestes que l'écran v1 (`administratio/peppol_invoices`) ; la garde
# est la lentille administratio du hub ; une facture d'un autre hub, ou de
# vente, n'existe pas ; un exercice clôturé refuse la pièce et la fiche le dit
# d'avance.
class ApiMyAdministratifPeppolTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @facture = @hub.billit_invoices.create!(
      billit_order_id: "doc_A1", direction: "cost", order_number: "F-0042", counterparty: "Pépinière Exemple SRL",
      counterparty_vat: "BE0712345678", counterparty_country: "BE", counterparty_email: "factures@exemple.org", peppol: true,
      order_date: Date.new(2026, 9, 24), paid: true, paid_date: Date.new(2026, 9, 25),
      amount_excl_vat_cents: 1156, vat_cents: 243, total_incl_vat_cents: 1399, vat_rate: "21",
      vat_groups: [ { "rate" => "21", "excl_cents" => 1156, "vat_cents" => 243 } ]
    )
    @facture.document.attach(io: StringIO.new("%PDF-1.4 exemple"), filename: "F-0042.pdf", content_type: "application/pdf")
    # La dépense née du relevé, « à compléter avec la facture PDF ».
    @banque = @hub.expenses.create!(name: "Plants Pépinière Exemple, septembre", supplier: "Pépinière Exemple SRL",
                                    amount_excl_vat_cents: 1399, vat_rate: "exempt", invoice_date: Date.new(2026, 9, 25),
                                    expense_type: "services_and_goods", status: "paid", payment_type: "bank_card",
                                    payment_date: Date.new(2026, 9, 25))
  end

  def connecter(user = @user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire(params = {})
    get "/api/v1/my/administratif/peppol", params: params
    assert_response :success
    JSON.parse(response.body)["administratif_peppol"]
  end

  def fiche(facture = @facture, params = {})
    get "/api/v1/my/administratif/peppol/#{facture.id}", params: params
    assert_response :success
    JSON.parse(response.body)["facture"]
  end

  def geste(facture, nom, params = {})
    post "/api/v1/my/administratif/peppol/#{facture.id}/#{nom}", params: params, as: :json, headers: ORIGINE
    JSON.parse(response.body)
  end

  test "la file : les deux vues comptées, la coquille, les colonnes de la personne, le total TTC" do
    @hub.billit_invoices.create!(billit_order_id: "vente-1", direction: "income", total_incl_vat_cents: 500, order_date: Date.new(2026, 9, 1))
    connecter
    p = lire
    assert_equal "a_traiter", p["vue"]
    assert_equal({ "a_traiter" => 1, "traitees" => 0 }, p["compteurs"])
    assert p["barre"] && p["contexte"]
    assert_equal "peppol_a_traiter", p["colonnes"]["table"]
    assert_equal %w[fournisseur], p["colonnes"]["requises"]
    assert_equal "Fournisseur", p["colonnes"]["libelles"]["fournisseur"]
    ligne = p["lignes"].sole
    assert_equal [ @facture.id, "2026-09-24", "Pépinière Exemple SRL", "F-0042", 1399, true ],
                 ligne.values_at("id", "date", "fournisseur", "numero", "ttc_cents", "pdf")
    assert_equal "Payée le 25/09/2026", ligne["paiement"]["libelle"]
    assert_equal [ 1, false, 1399 ], [ p["total"], p["tronque"], p["totaux"]["ttc_cents"] ]
    entree = p["barre"]["groupes"].flat_map { |g| g["entrees"] }.find { |e| e["cle"] == "peppol_invoices" }
    assert_match %r{\A/app/administration/peppol\?}, entree["url"]
    assert_equal 1, entree["badge"]
  end

  test "la fiche : ce que la facture dit, la dépense du relevé proposée en tête, la recherche d'une autre" do
    autre = @hub.expenses.create!(name: "Téléphonie du trimestre", amount_excl_vat_cents: 5_000, vat_rate: "exempt",
                                  invoice_date: Date.new(2026, 9, 1), expense_type: "services_and_goods")
    connecter
    f = fiche
    assert_equal [ "F-0042", "2026-09-24", 1156, 243, 1399, false ], f.values_at("numero", "date", "ht_cents", "tva_cents", "ttc_cents", "note_de_credit")
    assert_equal({ "nom" => "Pépinière Exemple SRL", "tva" => "BE0712345678", "email" => "factures@exemple.org", "pays" => "BE" }, f["fournisseur"])
    assert_equal [ { "taux" => "21 %", "ht_cents" => 1156, "tva_cents" => 243 } ], f["groupes_tva"]
    assert_equal "F-0042.pdf", f["pdf"]["nom"]
    assert_match %r{\A/rails/active_storage/}, f["pdf"]["url"]
    assert_equal({ "creer" => true, "rattacher" => true, "ecarter" => true, "remettre" => false }, f["gestes"])
    assert_nil f["verrou_creation"]
    p = f["propositions"].sole
    assert_equal [ @banque.id, true, "sûr", 0, false ], [ p["id"], p["meilleure"], p["niveau"]["libelle"], p["ecart_cents"], p["justifiee"] ]
    assert_includes p["raisons"], "montant exact"
    assert_equal "1 jour après la facture", p["ecart"]
    assert_match %r{\A/app/administration/expenses\?exercice=2026&piece=#{@banque.id}\z}, p["url"]
    assert_equal({ "q" => nil, "resultats" => [] }, f["recherche"])

    r = fiche(@facture, q: "Téléphonie")["recherche"]
    assert_equal [ autre.id ], r["resultats"].map { _1["id"] }
  end

  test "rattacher : la dépense reçoit le PDF, la TVA et le fournisseur ; la facture passe aux traitées" do
    connecter
    corps = nil
    assert_no_difference -> { @hub.expenses.count } do
      corps = geste(@facture, "rattacher", expense_id: @banque.id)
    end
    assert_response :success
    assert_equal "attached", corps["facture"]["statut"]["cle"]
    assert_equal @banque.id, corps["depense"]["id"]
    assert_match "rattachée", corps["message"]
    @banque.reload
    assert_equal [ %w[F-0042.pdf], "21", 243 ], [ @banque.documents.map { _1.filename.to_s }, @banque.vat_rate, @banque.vat_cents ]
    assert_equal "Pépinière Exemple SRL", @banque.supplier_contact.organisation_name

    p = lire(vue: "traitees")
    assert_equal({ "a_traiter" => 0, "traitees" => 1 }, p["compteurs"])
    ligne = p["lignes"].sole
    assert_equal [ "Rattachée", @banque.id, false ], [ ligne["statut"]["libelle"], ligne["depense"]["id"], ligne["remettre"] ]
    assert_equal "peppol_traitees", p["colonnes"]["table"]

    geste(@facture, "rattacher", expense_id: @banque.id)
    assert_response :unprocessable_content
    assert_equal "already_processed", JSON.parse(response.body).dig("error", "code")
  end

  test "créer la dépense : aux montants de la facture, avec son PDF, et le lien vers sa fiche" do
    connecter
    corps = geste(@facture, "creer")
    assert_response :created
    expense = @hub.expenses.find_by!(billit_order_id: "doc_A1")
    assert_equal [ 1399, true ], [ expense.total_incl_vat_cents, expense.documents.attached? ]
    assert_equal expense.id, corps["depense"]["id"]
    assert_equal "converted", corps["facture"]["statut"]["cle"]
    assert_equal expense.id, corps["facture"]["traitement"]["depense"]["id"]
  end

  test "écarter puis remettre à traiter" do
    connecter
    corps = geste(@facture, "ecarter")
    assert_response :success
    assert @facture.reload.ignored?
    assert_equal({ "creer" => false, "rattacher" => false, "ecarter" => false, "remettre" => true }, corps["facture"]["gestes"])
    assert_equal true, lire(vue: "traitees")["lignes"].sole["remettre"]

    geste(@facture, "remettre")
    assert_response :success
    assert @facture.reload.pending?
    geste(@facture, "remettre")
    assert_equal "already_processed", JSON.parse(response.body).dig("error", "code")
  end

  test "exercice clôturé : la fiche le dit d'avance, et créer ou rattacher est refusé (fiscal_year_closed)" do
    structure = Structure.default_for(@hub)
    year = @hub.fiscal_years.create!(structure: structure, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31))
    year.update_columns(status: "closed")
    connecter
    f = fiche
    assert_match "clôturé", f["verrou_creation"]
    assert_match "clôturé", f["propositions"].sole["verrou"]

    assert_no_difference -> { @hub.expenses.count } do
      geste(@facture, "creer")
    end
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", JSON.parse(response.body).dig("error", "code")

    geste(@facture, "rattacher", expense_id: @banque.id)
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", JSON.parse(response.body).dig("error", "code")
    assert @facture.reload.pending?
    assert_not @banque.reload.documents.attached?
  end

  test "isolation : facture ou dépense d'un autre hub, facture de vente, introuvables" do
    autre_hub = hubs(:catalunya)
    etrangere = autre_hub.billit_invoices.create!(billit_order_id: "doc_X", direction: "cost", total_incl_vat_cents: 100)
    vente = @hub.billit_invoices.create!(billit_order_id: "vente-2", direction: "income", total_incl_vat_cents: 100)
    depense_ailleurs = autre_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_cents: 1399, vat_rate: "exempt",
                                                  invoice_date: Date.new(2026, 9, 25), expense_type: "services_and_goods")
    connecter
    [ etrangere, vente ].each do |f|
      get "/api/v1/my/administratif/peppol/#{f.id}"
      assert_response :not_found
      geste(f, "ecarter")
      assert_response :not_found
    end
    geste(@facture, "rattacher", expense_id: depense_ailleurs.id)
    assert_response :not_found
    assert @facture.reload.pending?
    assert_not_includes lire["lignes"].map { _1["id"] }, etrangere.id
  end

  test "sans la lentille : 403 ; écrire exige la même origine" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get "/api/v1/my/administratif/peppol"
    assert_response :forbidden

    connecter
    post "/api/v1/my/administratif/peppol/#{@facture.id}/ecarter", as: :json
    assert_response :forbidden
    assert @facture.reload.pending?
  end

  test "relever la boîte : sans configuration, injoignable, puis une boîte vide" do
    connecter
    stub_singleton(RecommandConfig, :configured?, -> { false }) do
      post "/api/v1/my/administratif/peppol/relever", as: :json, headers: ORIGINE
    end
    assert_response :unprocessable_content
    assert_equal "recommand_not_configured", JSON.parse(response.body).dig("error", "code")

    releve = lambda do |http|
      client = RecommandClient.new(api_key: "k", api_secret: "s", company_id: "c_42", http: http)
      stub_singleton(RecommandConfig, :configured?, -> { true }) do
        stub_singleton(SalesInvoiceDelivery, :company_id_for, ->(_s) { "c_42" }) do
          stub_singleton(RecommandClient, :from_config, ->(**) { client }) do
            post "/api/v1/my/administratif/peppol/relever", as: :json, headers: ORIGINE
          end
        end
      end
    end
    releve.call(->(*) { raise SocketError, "getaddrinfo" })
    assert_response :bad_gateway
    assert_equal "recommand_unreachable", JSON.parse(response.body).dig("error", "code")

    releve.call(->(*) { [ 200, { "documents" => [] }.to_json ] })
    assert_response :success
    corps = JSON.parse(response.body)["releve"]
    assert_equal [ 0, 0, 1, "Aucune nouvelle facture reçue." ], corps.values_at("recuperees", "erreurs", "a_traiter", "message")
  end
end
