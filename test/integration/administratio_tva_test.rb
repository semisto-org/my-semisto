require "test_helper"

# TVA (audit comptable 2026-10-20, priorité 5) — l'écran TVA : fichier
# Intervat, dépôt inscrit, paiement, retrait ; et les mêmes gestes à l'API.
class AdministratioTvaFilingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    @structure = structures(:semisto_asbl)
    @structure.update!(address: "Rue du Bocage 12\n5530 Yvoir")
    @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "1000", vat_rate: "21", status: "received",
                          date: Date.new(2026, 8, 10))
    @params = { quarter: "2026-T3", structure_id: @structure.id }
  end

  test "l'écran propose le fichier, inscrit le dépôt puis le paiement" do
    get administratio_tva_path(@params)
    assert_response :success
    assert_select "[data-testid=tva-filing][data-filed=false]"
    assert_select "[data-testid=tva-due]", text: /25 octobre 2026/

    get intervat_administratio_tva_path(@params)
    assert_response :success
    assert_equal "application/xml", response.media_type
    assert_includes response.body, %(<Amount GridNumber="3">1000.00</Amount>)

    post declaration_administratio_tva_path(@params), params: { declaration: { filed_on: "2026-10-20", notes: "Accusé 123" } }
    assert_redirected_to administratio_tva_path(@params)
    declaration = @structure.vat_declarations.find_by!(year: 2026, quarter: 3)
    assert_equal 21_000, declaration.balance_cents

    patch declaration_administratio_tva_path(@params), params: { declaration: { paid_on: "2026-10-22", notes: "Accusé 123" } }
    assert_equal Date.new(2026, 10, 22), declaration.reload.paid_on

    @hub.revenues.create!(name: "Oubliée", amount_excl_vat_euros: "100", vat_rate: "21", status: "received", date: Date.new(2026, 9, 1))
    get administratio_tva_path(@params)
    assert_select "[data-testid=tva-filing][data-filed=true]"
    assert_select "[data-testid=tva-paid]", text: /22 octobre 2026/
    assert_select "[data-testid=tva-drift]", text: /1 000,00 € → 1 100,00 €/

    delete declaration_administratio_tva_path(@params)
    assert_not @structure.vat_declarations.exists?
    assert_equal "deleted", FinanceAuditEvent.where(auditable_type: "VatDeclaration").order(:sequence).last.action
  end

  # 2026-10-22 — régulariser un dépôt passé depuis l'écran (grille 61 / 62).
  test "l'écran ajoute une régularisation, la montre dans les grilles et la retire" do
    post regularisation_administratio_tva_path(@params), params: { adjustment: { grid: "61", amount: "29,50", reason: "Écart du T2 2026" } }
    assert_redirected_to administratio_tva_path(@params)
    adj = @hub.vat_adjustments.sole
    assert_equal [ "61", 2_950, 2026, 3 ], [ adj.grid, adj.amount_cents, adj.year, adj.quarter ]
    get administratio_tva_path(@params)
    assert_select "[data-testid=tva-regularisation]", text: /29,50.*Écart du T2 2026/m
    assert_select "[data-testid=tva-grid-61]", text: /29,50/
    delete destroy_regularisation_administratio_tva_path(@params.merge(adjustment_id: adj.id))
    assert_not VatAdjustment.exists?(adj.id)

    post regularisation_administratio_tva_path(@params), params: { adjustment: { grid: "61", amount: "beaucoup", reason: "x" } }
    assert_equal "Montant invalide.", flash[:alert]

    # MontantSaisi : « 1.234 » (trois décimales) ne se lit pas, au lieu de devenir 1,23 € ;
    # le point des milliers avec une virgule décimale se lit.
    post regularisation_administratio_tva_path(@params), params: { adjustment: { grid: "61", amount: "1.234", reason: "x" } }
    assert_equal "Montant invalide.", flash[:alert]
    assert_not VatAdjustment.exists?
    post regularisation_administratio_tva_path(@params), params: { adjustment: { grid: "62", amount: "1.234,50", reason: "Trop déclaré" } }
    assert_equal 123_450, @hub.vat_adjustments.sole.amount_cents
  end

  # Suivi compta de #80 : un trimestre couvert par un exercice clôturé ne se
  # régularise plus, ni à l'écran v1 ni à l'API (même verrou que les pièces).
  test "exercice clôturé : la régularisation n'entre plus et ne sort plus, à l'écran comme à l'API" do
    adj = @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 3, grid: "61", amount_cents: 2_950, reason: "Écart du T2 2026")
    year = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31))
    year.update_columns(status: "closed")

    get administratio_tva_path(@params)
    assert_select "[data-testid=tva-regularisation]", text: /Écart du T2 2026/
    assert_select "[data-testid=tva-regularisation-form]", count: 0
    assert_select "[data-testid=tva-regularisation] button", count: 0
    post regularisation_administratio_tva_path(@params), params: { adjustment: { grid: "62", amount: "10", reason: "Trop déclaré" } }
    assert_match "clôturé", flash[:alert]
    delete destroy_regularisation_administratio_tva_path(@params.merge(adjustment_id: adj.id))
    assert_match "clôturé", flash[:alert]
    assert_equal [ adj ], @hub.vat_adjustments.to_a

    token = ApiToken.create!(user: @user, hub: @hub, name: "tva", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    post "/api/v1/administratio/vat-adjustments", headers: auth, as: :json,
         params: @params.merge(grid: "62", amount_cents: 1_000, reason: "Trop déclaré")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")
    delete "/api/v1/administratio/vat-adjustments/#{adj.id}", headers: auth
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")
    assert_equal [ adj ], @hub.vat_adjustments.to_a

    # Un trimestre d'un exercice ouvert de la même structure reste libre.
    post "/api/v1/administratio/vat-adjustments", headers: auth, as: :json,
         params: @params.merge(quarter: "2027-T1", grid: "62", amount_cents: 1_000, reason: "Trop déclaré")
    assert_response :created
  end

  test "API : une structure d'un autre hub ou inconnue donne 404, sans repli sur la structure par défaut" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "tva", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    [ structures(:catalunya_default).id, 0 ].each do |id|
      post "/api/v1/administratio/vat-adjustments", headers: auth, as: :json,
           params: { quarter: "2026-T3", structure_id: id, grid: "61", amount_cents: 2_950, reason: "Écart" }
      assert_response :not_found
    end
    assert_not VatAdjustment.exists?
    post "/api/v1/administratio/vat-adjustments", headers: auth, as: :json,
         params: { quarter: "2026-T3", grid: "61", amount_cents: 2_950, reason: "Écart" }
    assert_response :created
    assert_equal Structure.default_for(@hub), @hub.vat_adjustments.sole.structure
  end

  test "un membre non admin ne dépose pas" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    post declaration_administratio_tva_path(@params), params: { declaration: { filed_on: "2026-10-20" } }
    assert_not @structure.vat_declarations.exists?
  end

  test "un fichier impossible renvoie à l'écran avec ce qui manque" do
    @structure.update!(enterprise_number: "")
    get intervat_administratio_tva_path(@params)
    assert_redirected_to administratio_tva_path(@params)
    assert_match "numéro d'entreprise", flash[:alert]
  end

  test "l'API rend la déclaration, le fichier et les dépôts" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "tva", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/administratio/vat", headers: auth, params: @params
    assert_response :success
    body = response.parsed_body["vat_return"]
    assert_equal [ 100_000, 21_000, 21_000 ], [ body["grids"]["03"], body["grids"]["54"], body["balance_cents"] ]
    assert_equal "2026-10-25", body["due_on"]
    assert_nil body["declaration"]

    get "/api/v1/administratio/vat/intervat", headers: auth, params: @params
    assert_response :success
    assert_includes response.body, "VATConsignment"

    post "/api/v1/administratio/vat-declarations", headers: auth, as: :json,
         params: @params.merge(filed_on: "2026-10-20")
    assert_response :created
    id = response.parsed_body["vat_declaration"]["id"]
    assert_equal "2026-T3", response.parsed_body["vat_declaration"]["period"]

    patch "/api/v1/administratio/vat-declarations/#{id}", headers: auth, as: :json, params: { paid_on: "2026-10-22" }
    assert_equal "2026-10-22", response.parsed_body["vat_declaration"]["paid_on"]

    get "/api/v1/administratio/vat", headers: auth, params: @params
    assert_equal({}, response.parsed_body["vat_return"]["declaration"]["drift"])

    post "/api/v1/administratio/vat-declarations", headers: auth, as: :json, params: @params
    assert_response :unprocessable_content

    delete "/api/v1/administratio/vat-declarations/#{id}", headers: auth
    assert_response :no_content

    # 2026-10-22 — un dépôt fait avant My Semisto : les grilles telles que déposées.
    post "/api/v1/administratio/vat-declarations", headers: auth, as: :json,
         params: @params.merge(filed_on: "2026-10-20", grids: { "03" => 90_000, "54" => 18_900, "71" => 18_900, "82" => 0 })
    assert_response :created
    filed = response.parsed_body["vat_declaration"]
    assert_equal [ 18_900, { "03" => 90_000, "54" => 18_900, "71" => 18_900 } ], filed.values_at("balance_cents", "grids")
    get "/api/v1/administratio/vat", headers: auth, params: @params
    assert_equal [ 90_000, 100_000 ], response.parsed_body["vat_return"]["declaration"]["drift"]["03"]
    delete "/api/v1/administratio/vat-declarations/#{filed["id"]}", headers: auth

    post "/api/v1/administratio/vat-declarations", headers: auth, as: :json,
         params: @params.merge(grids: { "71" => "beaucoup" })
    assert_equal "invalid_grids", response.parsed_body.dig("error", "code")

    # 2026-10-22 — les régularisations 61/62.
    post "/api/v1/administratio/vat-adjustments", headers: auth, as: :json,
         params: @params.merge(grid: "61", amount_cents: 2_950, reason: "Écart du T2 2026")
    assert_response :created
    adj_id = response.parsed_body.dig("vat_adjustment", "id")
    get "/api/v1/administratio/vat", headers: auth, params: @params
    body = response.parsed_body["vat_return"]
    assert_equal [ 2_950, 21_000 + 2_950 ], [ body["grids"]["61"], body["balance_cents"] ]
    assert_equal [ "61" ], body["adjustments"].map { _1["grid"] }
    get "/api/v1/administratio/vat-adjustments", headers: auth, params: @params
    assert_equal [ adj_id ], response.parsed_body["vat_adjustments"].map { _1["id"] }
    post "/api/v1/administratio/vat-adjustments", headers: auth, as: :json, params: @params.merge(grid: "61", amount_cents: 0, reason: "x")
    assert_response :unprocessable_content
    delete "/api/v1/administratio/vat-adjustments/#{adj_id}", headers: auth
    assert_response :no_content
  end
end

# Listing clients annuel (priorité 5, partie 2) — l'écran, son fichier, l'API ;
# et le n° de TVA saisi sur la fiche contact.
class AdministratioClientListingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    @structure = structures(:semisto_asbl)
    @structure.update!(address: "Rue du Bocage 12\n5530 Yvoir")
    @commune = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune d'Essai", vat_number: "BE0412345614")
    @asso = @hub.contacts.create!(kind: "organisation", organisation_name: "Asso sans numéro")
    [ @commune, @asso ].each do |contact|
      @hub.revenues.create!(name: "Prestation", amount_excl_vat_euros: "1000", vat_rate: "21", status: "received",
                            date: Date.new(2025, 6, 10), contact: contact, structure: @structure)
    end
    @params = { year: 2025, structure_id: @structure.id }
  end

  # La page est celle de l'écran React (`/app/administratif/tva/listing`) : ce que la v1 montrait
  # (clients, à compléter, néant, fichier prêt ou non) est lu par `GET /my/administratif/tva/listing`
  # (`api_my_administratif_tva_listing_test.rb`) et rendu par `TvaListing.test.tsx`. Ici, le lien
  # de la page TVA, la redirection et le fichier XML, qui reste servi par la v1.
  test "la page du listing mène à l'écran React ; le fichier XML reste servi" do
    get administratio_tva_path(structure_id: @structure.id)
    assert_select "[data-testid=tva-link-listing][href=?]", listing_administratio_tva_path(structure_id: @structure.id)

    get listing_administratio_tva_path(@params)
    assert_redirected_to "/app/administratif/tva/listing?annee=2025&structure_id=#{@structure.id}"

    get listing_administratio_tva_path(@params.merge(format: :xml))
    assert_response :success
    assert_equal "application/xml", response.media_type
    assert_includes response.body, %(<ns2:CompanyVATNumber issuedBy="BE">0412345614</ns2:CompanyVATNumber>)

    get listing_administratio_tva_path(year: 2024, structure_id: @structure.id)
    assert_redirected_to "/app/administratif/tva/listing?annee=2024&structure_id=#{@structure.id}"
    get listing_administratio_tva_path(year: 2024, structure_id: @structure.id, format: :xml)
    assert_redirected_to listing_administratio_tva_path(year: 2024, structure_id: @structure.id)
  end

  test "le n° de TVA se saisit sur la fiche contact, contrôlé" do
    get edit_contacto_contact_path(@asso)
    assert_select "[data-controller~=numero-tva] input[name='contact[vat_number]'][data-numero-tva-target=field]"

    patch contacto_contact_path(@asso), params: { contact: { vat_number: "BE0207.362.938" } }
    assert_nil @asso.reload.vat_number
    patch contacto_contact_path(@asso), params: { contact: { vat_number: "0207.362.937" } }
    assert_equal "BE0207362937", @asso.reload.vat_number
  end

  test "l'API donne le listing et son fichier" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "listing", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/administratio/vat/listing", headers: auth, params: @params
    assert_response :success
    body = response.parsed_body["client_listing"]
    assert_equal [ "BE0412345614" ], body["clients"].map { _1["vat_number"] }
    assert_equal 100_000, body["turnover_sum_cents"]
    assert_equal [ @asso.id ], body["missing"].map { _1["contact_id"] }
    assert_equal "2026-03-31", body["due_on"]

    get "/api/v1/administratio/vat/listing/xml", headers: auth, params: @params
    assert_response :success
    assert_includes response.body, "ClientListingConsignment"

    get "/api/v1/administratio/vat/listing/xml", headers: auth, params: { year: 2024 }
    assert_response :unprocessable_content
    assert_equal [ "nihil" ], response.parsed_body.dig("error", "blockers")
  end
end
