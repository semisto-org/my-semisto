require "test_helper"

# v2 (C7) : les réglages simples et les intégrations du hub en React
# (`/api/v1/my/hub/reglages/{simples,nova,jetons}`). Garde admin partout,
# lecture dans le hub courant seulement, et la révocation d'un jeton (qui
# n'avait pas d'API) par `ApiToken#revoke!`.
class ApiMyHubSimplesTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/reglages".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def corps = JSON.parse(response.body)

  test "un membre non admin : 403 en lecture comme en révocation, le jeton reste actif" do
    jeton = ApiToken.create!(user: @admin, hub: @hub, name: "outil (essai)")
    sign_in_as @membre
    post switch_hub_path(@hub)
    %w[simples nova jetons].each do |ecran|
      get "#{BASE}/#{ecran}"
      assert_response :forbidden, ecran
    end
    delete "#{BASE}/jetons/#{jeton.id}", headers: MEME_ORIGINE
    assert_response :forbidden
    assert_nil jeton.reload.revoked_at
  end

  test "simples : la navigation et l'état des cinq réglages, comme les écrans v1" do
    @hub.update!(default_locale: "fr", vat_rates_text: "0, 6, 21", mileage_rate_euros: "0,40")
    ::Financio::Settings.update!(@hub, "safety_months" => "4", "reference_hourly_rate_cents" => 8500)
    WelcomeScreen.store!(@hub, true)

    get "#{BASE}/simples"
    assert_response :success
    s = corps["hub_reglages_simples"]
    entrees = s["navigation"].flat_map { |g| g["entrees"] }.to_h { |e| [ e["cle"], e["url"] ] }
    assert_equal "/app/hub/reglages/langue", entrees["langue"]
    assert_equal "/app/hub/reglages/finances", entrees["finances"]
    assert_equal "/app/hub/reglages/fiscalite", entrees["fiscalite"]
    assert_equal "/app/hub/reglages/accueil", entrees["accueil"]
    assert_equal "/app/hub/reglages/google", entrees["google"]
    assert_equal "/app/hub/reglages/nova", entrees["nova"]
    assert_equal "/app/hub/reglages/jetons", entrees["jetons"]
    assert_equal "/app/conges-scolaires", entrees["conges"]
    assert_equal "/app/administratif/categories", entrees["categories_comptables"]

    assert_equal "fr", s["langue"]["actuelle"]
    assert_includes s["langue"]["choix"].map { |c| c["cle"] }, "fr"
    assert_equal 4.0, s["finances"]["mois_securite"].to_f
    assert_equal "85,00", s["finances"]["taux_horaire"]
    assert_equal "0, 6, 21", s["fiscalite"]["taux_tva"]
    assert_equal "0,40", s["fiscalite"]["tarif_km"]
    assert_equal false, s["google"]["allume"]
    assert s["google"].key?("compte")
    assert_equal true, s["accueil"]["allume"]
    assert_equal "http://www.example.com/welcome", s["accueil"]["adresse"]
  end

  test "simples : l'écran d'accueil éteint ne donne pas d'adresse" do
    WelcomeScreen.store!(@hub, false)
    get "#{BASE}/simples"
    assert_nil corps["hub_reglages_simples"]["accueil"]["adresse"]
  end

  test "simples : les écritures passent par /hub_settings, comme avant" do
    patch "/api/v1/hub_settings/fiscality", params: { vat_rates_text: "0, 21", mileage_rate_euros: "0,38" }, headers: MEME_ORIGINE, as: :json
    assert_response :success
    get "#{BASE}/simples"
    assert_equal "0, 21", corps["hub_reglages_simples"]["fiscalite"]["taux_tva"]
    assert_equal "0,38", corps["hub_reglages_simples"]["fiscalite"]["tarif_km"]
  end

  test "nova : propositions, savoirs, gabarits et dépôts du hub ; rien d'un autre hub ; jamais le jeton d'un dépôt" do
    type = @hub.meeting_types.create!(name: "Semisto Day (essai)")
    propose = NovaSkill.create!(hub: @hub, title: "Tarif des stages", kind: NovaSkill::SAVOIR, body: "<p>45 € la journée</p>", pending: true, enabled: false, proposed_by: @membre)
    NovaSkill.create!(hub: @hub, title: "Horaires", kind: NovaSkill::SAVOIR, body: "<p>9 h</p>")
    NovaSkill.create!(hub: @hub, title: "Compte rendu", kind: NovaSkill::MINUTES_TEMPLATE, meeting_type: type, body: "<h2>Plan</h2>")
    NovaSkill.create!(hub: @autre_hub, title: "Ailleurs", kind: NovaSkill::SAVOIR, body: "<p>x</p>")
    @hub.nova_skill_repos.create!(repo_url: "https://github.com/exemple/nova-skills", access_token: "secret-essai", enabled: true)

    get "#{BASE}/nova"
    assert_response :success
    n = corps["hub_reglages_nova"]
    assert_equal [ propose.id ], n["propositions"].map { |x| x["id"] }
    assert_equal @membre.display_name, n["propositions"].first["propose_par"]
    assert_equal [ "Horaires" ], n["savoirs"].map { |x| x["titre"] }
    assert_includes n["savoirs"].first["corps_html"], "9 h"
    assert_equal({ "id" => type.id, "nom" => "Semisto Day (essai)" }, n["gabarits"].first["type_reunion"])
    assert_not_includes response.body, "Ailleurs"
    assert_equal true, n["depots"].first["jeton"]
    assert_not_includes response.body, "secret-essai"
    assert_includes n["types_reunion"].map { |t| t["nom"] }, "Semisto Day (essai)"
  end

  test "jetons : ceux du hub seulement, sans secret ; la révocation marche, dans le hub seulement" do
    jeton = ApiToken.create!(user: @membre, hub: @hub, name: "outil (essai)")
    ailleurs = ApiToken.create!(user: @membre, hub: @autre_hub, name: "ailleurs (essai)")

    get "#{BASE}/jetons"
    assert_response :success
    j = corps["hub_reglages_jetons"]
    noms = j["jetons"].map { |x| x["nom"] }
    assert_includes noms, "outil (essai)"
    assert_not_includes noms, "ailleurs (essai)"
    assert_not_includes response.body, jeton.token_digest
    ligne = j["jetons"].find { |x| x["id"] == jeton.id }
    assert_equal @membre.full_name, ligne["personne"]
    assert_equal "Jamais utilisé", ligne["dernier_usage"]
    assert_equal false, ligne["revoque"]

    delete "#{BASE}/jetons/#{jeton.id}", headers: MEME_ORIGINE
    assert_response :success
    assert_equal true, corps["jeton"]["revoque"]
    assert jeton.reload.revoked_at.present?

    delete "#{BASE}/jetons/#{ailleurs.id}", headers: MEME_ORIGINE
    assert_response :not_found
    assert_nil ailleurs.reload.revoked_at
  end

  test "révoquer : une requête d'une autre origine avec le cookie est refusée" do
    jeton = ApiToken.create!(user: @membre, hub: @hub, name: "outil (essai)")
    delete "#{BASE}/jetons/#{jeton.id}", headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden
    assert_nil jeton.reload.revoked_at
  end
end
