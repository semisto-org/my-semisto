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
    [ administratio_caisse_path ].each do |path|
      get path
      assert_response :success
      assert_select "details[data-testid=administratio-structure]", false, "pas de sélecteur attendu sur #{path}"
    end
  end

  test "le sélecteur de structure apparaît sur les écrans servis quand il y a plusieurs structures" do
    [ administratio_caisse_path ].each do |path|
      get path
      assert_response :success
      assert_select "details[data-testid=administratio-structure]", true, "sélecteur attendu sur #{path}"
    end
  end

  # ── AG ───────────────────────────────────────────────────────────────────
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
  # La liste est l'écran React : le filtre par structure se prouve dans `api_my_administratif_membres_test.rb`
  # (« la structure de la barre filtre les adhésions »), les pastilles qui le conservent dans `Membres.test.tsx`,
  # le sélecteur (absent d'un hub mono-structure) dans `Membres.test.tsx` aussi ; la redirection emporte la structure
  # du hub, jamais celle d'un autre (`redirections_react_test.rb`).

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
