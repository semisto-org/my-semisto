require "test_helper"

# Audit comptable (priorité 6, partie 2) — l'écran Subsides : enregistrer une
# décision, y relier tranches et dépenses, détacher ; l'annexe pré-remplie ; l'API.
class AdministratioSubsidiesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    @structure = Structure.default_for(@hub)
    @year = Date.current.year
    @tranche = @hub.revenues.create!(name: "Tranche SPW", amount_excl_vat_cents: 3_000_00, vat_rate: "exempt", legal_rubric: "subsides",
                                     status: "received", date: Date.new(@year, 2, 1), received_at: Date.new(@year, 2, 1), structure: @structure)
    @depense = @hub.expenses.create!(name: "Plants subsidiés", amount_excl_vat_cents: 1_200_00, vat_rate: "6", status: "paid",
                                     invoice_date: Date.new(@year, 1, 15), structure: @structure)
  end

  test "enregistrer, relier, détacher" do
    # La liste (vide, puis remplie) et le formulaire sont l'écran React : les pages v1 y mènent
    # (règle prouvée par `api_my_administratif_subsides_test.rb`, « la liste » et « créer, modifier »).
    get administratio_subsidies_path
    assert_redirected_to "/app/administration/subsidies?structure_id=#{@structure.id}"
    get new_administratio_subsidy_path
    assert_redirected_to "/app/administration/subsidies?piece=nouveau&structure_id=#{@structure.id}"

    post administratio_subsidies_path, params: { subsidy: { title: "Haies 2026", funder_name: "SPW", status: "granted", granted: "5 000",
                                                            period_starts_on: Date.new(@year, 1, 1), period_ends_on: Date.new(@year, 12, 31),
                                                            report_due_on: Date.new(@year + 1, 3, 31) } }
    subsidy = @hub.subsidies.last
    assert_equal 5_000_00, subsidy.granted_cents
    assert_redirected_to administratio_subsidy_path(subsidy)
    # Les pièces candidates à relier (tranche et dépense de la structure) sont celles de l'API (« la fiche »).
    assert_includes subsidy.candidate_revenues.map(&:id), @tranche.id
    assert_includes subsidy.candidate_expenses.map(&:id), @depense.id

    post link_administratio_subsidy_path(subsidy), params: { kind: "revenues", ids: [ @tranche.id ] }
    post link_administratio_subsidy_path(subsidy), params: { kind: "expenses", ids: [ @depense.id ] }
    subsidy.reload
    assert_equal [ 3_000_00, 2_000_00, 1_200_00 ], [ subsidy.received_cents, subsidy.to_receive_cents, subsidy.justified_cents ]
    get administratio_subsidy_path(subsidy)
    assert_redirected_to "/app/administration/subsidies?piece=#{subsidy.id}&structure_id=#{@structure.id}"

    fy = FiscalYear.ensure_for(@structure).find { |y| y.starts_on.year == @year }
    # L'annexe est un tiroir de l'écran React : sa page v1 y mène, l'API donne le texte pré-rempli des subsides.
    get annexe_administratio_fiscal_year_path(fy)
    assert_redirected_to "/app/administration/fiscal-years?fiche=#{fy.id}&mode=annexe&structure_id=#{@structure.id}"
    get "/api/v1/my/administration/fiscal-years/#{fy.id}"
    assert_response :success
    droits = response.parsed_body.dig("exercice", "annexe", "textes").find { |t| t["cle"] == "droits_engagements" }
    assert_match "Haies 2026", droits["valeur"]
    assert_match I18n.t("administratio.fiscal_years.annex.fields.droits_engagements_subsidies"), droits["aide"]

    delete unlink_administratio_subsidy_path(subsidy), params: { kind: "expenses", piece_id: @depense.id }
    assert_nil @depense.reload.subsidy_id

    patch administratio_subsidy_path(subsidy), params: { subsidy: { title: "" } }
    assert_response :unprocessable_content
    delete administratio_subsidy_path(subsidy)
    assert_nil @tranche.reload.subsidy_id
  end

  test "l'API : créer, relier, lire, détacher" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "subsides", scopes: %w[administratio])
    headers = { "Authorization" => "Bearer #{token.raw_token}" }
    post api_v1_administratio_subsidies_path, params: { title: "Haies", status: "granted", granted_cents: 5_000_00 }, headers: headers, as: :json
    assert_response :created
    id = response.parsed_body.dig("subsidy", "id")

    post link_api_v1_administratio_subsidy_path(id), params: { revenue_ids: [ @tranche.id ], expense_ids: [ @depense.id ] }, headers: headers, as: :json
    body = response.parsed_body["subsidy"]
    assert_equal 2_000_00, body["to_receive_cents"]
    assert_equal [ @depense.id ], body["expense_ids"]

    post link_api_v1_administratio_subsidy_path(id), params: { revenue_ids: [ 0 ] }, headers: headers, as: :json
    assert_response :not_found

    post unlink_api_v1_administratio_subsidy_path(id), params: { expense_ids: [ @depense.id ] }, headers: headers, as: :json
    assert_empty response.parsed_body.dig("subsidy", "expense_ids")
    get api_v1_administratio_subsidies_path, headers: headers
    assert_equal 1, response.parsed_body["subsidies"].size
  end
end
