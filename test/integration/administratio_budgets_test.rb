require "test_helper"

# Audit comptable (priorité 6) — l'écran Budget : créer pré-rempli, corriger une
# ligne, budgéter un hors-budget, faire approuver par l'AG ; et le même par l'API.
class AdministratioBudgetsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0)
    @year = Date.current.year
    @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "8000", vat_rate: "21", status: "received",
                          date: Date.new(@year - 1, 3, 1), category: "Formations", pole: @academy, structure: @structure)
    @hub.expenses.create!(name: "Imprévu", amount_excl_vat_euros: "300", vat_rate: "21", status: "paid",
                          invoice_date: Date.new(@year, 1, 2), category: "Réparations", pole_ids: [ @academy.id ], structure: @structure)
  end

  # La page du budget est en React ; ce test garde les gestes v1 (POST, PATCH, DELETE) et
  # leurs effets sur le modèle. Ce que l'écran montre (hors budget, bandeau d'approbation,
  # montants figés) est prouvé par `api_my_administratif_budget_test.rb`.
  test "la page du budget redirige vers React, avec la structure et l'année retenues" do
    get administratio_budget_path(structure_id: @structure.id, year: @year)
    assert_redirected_to "/app/administration/budget?annee=#{@year}&structure_id=#{@structure.id}"
    get administratio_budget_path # sans paramètre : structure par défaut du hub, exercice en cours
    assert_redirected_to "/app/administration/budget?annee=#{@year}&structure_id=#{@structure.id}"
  end

  test "pré-remplir, corriger, budgéter le hors-budget, approuver puis retirer" do
    post administratio_budget_path(structure_id: @structure.id, year: @year, prefill: "1")
    assert_redirected_to administratio_budget_path(structure_id: @structure.id, year: @year)
    budget = @hub.budgets.find_by!(structure: @structure, year: @year)
    assert_equal [ "Formations" ], budget.lines.pluck(:category), "le réalisé de l'année d'avant devient le prévu"

    line = budget.lines.first
    patch administratio_budget_line_path(line), params: { budget_line: { amount: "9 000,50" } }
    assert_equal 900_050, line.reload.amount_cents

    post administratio_budget_lines_path(budget_id: budget.id),
         params: { budget_line: { kind: "expense", pole_id: @academy.id, category: "Réparations", amount: "300" } }
    assert_redirected_to administratio_budget_path(structure_id: @structure.id, year: @year, anchor: "lignes")
    assert_equal 2, budget.lines.reload.size

    ag = @hub.general_assemblies.create!(held_on: Date.new(@year, 3, 15), structure: @structure)
    patch approbation_administratio_budget_path(structure_id: @structure.id, year: @year), params: { approved_by_assembly_id: ag.id }
    assert budget.reload.approved?

    patch administratio_budget_line_path(line), params: { budget_line: { amount: "1" } }
    assert_equal 900_050, line.reload.amount_cents

    delete approbation_administratio_budget_path(structure_id: @structure.id, year: @year)
    assert budget.reload.draft?
  end

  test "un membre non admin ne note pas l'approbation" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    budget = Budget.for(@structure, @year).tap(&:save!)
    ag = @hub.general_assemblies.create!(held_on: Date.new(@year, 3, 15), structure: @structure)
    patch approbation_administratio_budget_path(structure_id: @structure.id, year: @year), params: { approved_by_assembly_id: ag.id }
    assert budget.reload.draft?
  end

  test "l'API : créer pré-rempli, lire le réalisé, corriger une ligne, approuver" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "budget", scopes: %w[administratio])
    headers = { "Authorization" => "Bearer #{token.raw_token}" }
    post api_v1_administratio_budgets_path, params: { structure_id: @structure.id, year: @year, prefill: true }, headers: headers, as: :json
    assert_response :created
    body = response.parsed_body["budget"]
    assert_equal 800_000, body["revenues_cents"]
    assert_equal [ "Réparations" ], body["comparison"]["rows"].select { |r| r["unbudgeted"] }.map { |r| r["category"] }

    post api_v1_administratio_budgets_path, params: { structure_id: @structure.id, year: @year }, headers: headers, as: :json
    assert_equal "already_exists", response.parsed_body.dig("error", "code")

    line_id = body["comparison"]["rows"].first["line_id"]
    patch api_v1_administratio_budget_line_path(line_id), params: { amount_cents: 700_000 }, headers: headers, as: :json
    assert_response :success

    ag = @hub.general_assemblies.create!(held_on: Date.new(@year, 3, 15), structure: @structure)
    post approve_api_v1_administratio_budget_path(body["id"]), params: { approved_by_assembly_id: ag.id }, headers: headers, as: :json
    assert_equal "approved", response.parsed_body.dig("budget", "status")

    patch api_v1_administratio_budget_line_path(line_id), params: { amount_cents: 1 }, headers: headers, as: :json
    assert_response :unprocessable_content
    delete api_v1_administratio_budget_path(body["id"]), headers: headers
    assert_equal "budget_approved", response.parsed_body.dig("error", "code")
  end
end
