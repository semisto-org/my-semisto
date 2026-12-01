require "test_helper"

# #405 — écrans et API de la phase 2 des structures : sélecteurs/filtres structure
# (AG, Membres, Caisse, Vue d'ensemble), et `structure_id` exposé par l'API.
class AdministratioStructuresPhase2Test < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @default = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  # ── Sélecteurs visibles seulement si le hub tient plusieurs structures ───
  test "le sélecteur de structure n'apparaît pas dans un hub mono-structure" do
    @yggdrasil.destroy! # il ne reste que la structure par défaut
    [ administratio_general_assemblies_path, administratio_members_path,
      administratio_caisse_path, administratio_overview_path ].each do |path|
      get path
      assert_response :success
      assert_select "details[data-testid=administratio-structure]", false, "pas de sélecteur attendu sur #{path}"
    end
  end

  test "le sélecteur de structure apparaît sur les quatre écrans quand il y a plusieurs structures" do
    [ administratio_general_assemblies_path, administratio_members_path,
      administratio_caisse_path, administratio_overview_path ].each do |path|
      get path
      assert_response :success
      assert_select "details[data-testid=administratio-structure]", true, "sélecteur attendu sur #{path}"
    end
  end

  # ── AG ───────────────────────────────────────────────────────────────────
  test "la liste des AG filtre par structure et badge celles qui ne sont pas la structure par défaut" do
    @hub.general_assemblies.create!(held_on: Date.current + 10.days, title: "AG Semisto", structure: @default)
    @hub.general_assemblies.create!(held_on: Date.current + 20.days, title: "AG Yggdrasil", structure: @yggdrasil)

    get administratio_general_assemblies_path
    assert_match "AG Semisto", response.body
    assert_match "AG Yggdrasil", response.body
    assert_select "[data-testid=structure-badge]", text: @yggdrasil.name # badge sur la non-défaut…
    assert_select "[data-testid=structure-badge]", { count: 1 }          # …et seulement elle

    get administratio_general_assemblies_path(structure_id: @yggdrasil.id)
    assert_match "AG Yggdrasil", response.body
    assert_no_match(/AG Semisto/, response.body)
  end

  test "créer une AG dans une structure choisie" do
    assert_difference -> { @hub.general_assemblies.count }, 1 do
      post administratio_general_assemblies_path, params: {
        general_assembly: { held_on: Date.current + 30.days, title: "AG extraordinaire", structure_id: @yggdrasil.id }
      }
    end
    assert_equal @yggdrasil, @hub.general_assemblies.order(:id).last.structure
  end

  test "une AG ne peut pas être rattachée à la structure d'un autre hub" do
    foreign = structures(:catalunya_default)
    post administratio_general_assemblies_path, params: {
      general_assembly: { held_on: Date.current + 5.days, title: "AG pirate", structure_id: foreign.id }
    }
    assert_response :unprocessable_entity
    assert_nil @hub.general_assemblies.find_by(title: "AG pirate")
  end

  # ── Membres ──────────────────────────────────────────────────────────────
  test "la liste des membres filtre par structure et conserve le filtre dans les pastilles" do
    one = member_enrollments(:one_wallonie)
    two = member_enrollments(:two_wallonie)
    one.update!(structure: @yggdrasil)
    two.update!(structure: @default)

    get administratio_members_path(structure_id: @yggdrasil.id)
    assert_response :success
    assert_match one.member.name, response.body
    assert_no_match(/#{Regexp.escape(two.member.name)}/, response.body)
    # Les pastilles type/cotisation conservent la structure sélectionnée.
    assert_select "[data-testid=type-filter] a[href*='structure_id=#{@yggdrasil.id}']"
    assert_select "[data-testid=fee-status-filter] a[href*='structure_id=#{@yggdrasil.id}']"
  end

  # ── Caisse : une par structure ───────────────────────────────────────────
  test "la caisse affichée est celle de la structure demandée" do
    ygg_caisse = CashAccount.caisse_for(@hub, structure: @yggdrasil)
    ygg_caisse.transactions.create!(date: Date.current, amount_cents: 4_200, source: "manual", currency: "EUR")
    CashAccount.caisse_for(@hub, structure: @default)
      .transactions.create!(date: Date.current, amount_cents: 1_100, source: "manual", currency: "EUR")

    get administratio_caisse_path(structure_id: @yggdrasil.id)
    assert_response :success
    assert_match "42,00", response.body      # solde de la caisse Yggdrasil
    assert_no_match(/11,00/, response.body)  # pas celui de la caisse par défaut

    get administratio_caisse_path # sans paramètre : structure par défaut
    assert_response :success
    assert_match "11,00", response.body
  end

  # ── Vue d'ensemble : KPIs par structure ──────────────────────────────────
  test "la vue d'ensemble restreint ses KPIs à la structure sélectionnée" do
    @hub.expenses.create!(name: "Dépense Semisto", amount_excl_vat_euros: "100", vat_rate: "0", status: "paid",
                          payment_type: "bank_transfer", invoice_date: Date.current, expense_type: "merchandise",
                          structure: @default)
    @hub.expenses.create!(name: "Dépense Yggdrasil", amount_excl_vat_euros: "250", vat_rate: "0", status: "paid",
                          payment_type: "bank_transfer", invoice_date: Date.current, expense_type: "merchandise",
                          structure: @yggdrasil)

    get administratio_overview_path(structure_id: @yggdrasil.id)
    assert_response :success
    assert_match "250,00", response.body
    assert_no_match(/100,00/, response.body)

    get administratio_overview_path # toutes structures : total agrégé
    assert_response :success
    assert_match "350,00", response.body
  end

  # ── Barème par structure ─────────────────────────────────────────────────
  test "créer un barème dans une structure choisie" do
    assert_difference -> { @hub.membership_fee_rates.count }, 1 do
      post administratio_membership_fee_rates_path, params: {
        membership_fee_rate: { membership_type: "adherent", valid_from: Date.current + 1.year,
                               structure_id: @yggdrasil.id, amount_euros: "35,00" }
      }
    end
    rate = @hub.membership_fee_rates.order(:id).last
    assert_equal @yggdrasil, rate.structure
    assert_equal 3_500, rate.amount_cents
  end

  # ── API ──────────────────────────────────────────────────────────────────
  test "l'API expose structure_id sur les notes de frais km et les adhésions" do
    claim = @hub.mileage_claims.create!(user: @user, kilometers: 10, period: "01/2026", structure: @yggdrasil)
    grant!(@user, :administratio, hub: @hub) # ISC-372
    token = ApiToken.create!(hub: @hub, user: @user, name: "test #405", scopes: %w[administratio])

    get "/api/v1/administratio/mileage_claims/#{claim.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal @yggdrasil.id, JSON.parse(response.body).dig("mileage_claim", "structure_id")

    # Les adhésions s'exposent en liste (pas de `show`) et sous le scope `projecto`.
    projecto = ApiToken.create!(hub: @hub, user: @user, name: "test #405 projecto", scopes: %w[projecto])
    get "/api/v1/member_enrollments", headers: { "Authorization" => "Bearer #{projecto.raw_token}" }
    assert_response :success
    serialized = JSON.parse(response.body).fetch("member_enrollments")
      .find { |e| e["id"] == member_enrollments(:one_wallonie).id }
    assert_equal @default.id, serialized["structure_id"]
  end

  test "le schéma OpenAPI servi décrit structure_id sur MileageClaim et MemberEnrollment" do
    get "/api/v1/openapi.json"
    assert_response :success
    schemas = JSON.parse(response.body).dig("components", "schemas")
    assert schemas.dig("MileageClaim", "properties").key?("structure_id")
    assert schemas.dig("MemberEnrollment", "properties").key?("structure_id")
  end
end
