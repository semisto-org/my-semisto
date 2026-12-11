require "test_helper"

# v2 (C7) : les réglages simples et les intégrations du hub en React
# (`/api/v1/my/hub/settings/{simple,nova,api_tokens}`). Garde admin partout,
# lecture dans le hub courant seulement, et la révocation d'un jeton (qui
# n'avait pas d'API) par `ApiToken#revoke!`.
class ApiMyHubSettingsTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/settings".freeze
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
    %w[simple nova nova_usage api_tokens].each do |ecran|
      get "#{BASE}/#{ecran}"
      assert_response :forbidden, ecran
    end
    delete "#{BASE}/api_tokens/#{jeton.id}", headers: MEME_ORIGINE
    assert_response :forbidden
    assert_nil jeton.reload.revoked_at
  end

  test "simple : la navigation et l'état des cinq réglages, comme les écrans v1" do
    @hub.update!(default_locale: "fr", vat_rates_text: "0, 6, 21", mileage_rate_euros: "0,40")
    ::Financio::Settings.update!(@hub, "safety_months" => "4", "reference_hourly_rate_cents" => 8500)
    WelcomeScreen.store!(@hub, true)

    get "#{BASE}/simple"
    assert_response :success
    s = corps["hub_simple_settings"]
    entrees = s["navigation"].flat_map { |g| g["entrees"] }.to_h { |e| [ e["cle"], e["url"] ] }
    assert_equal "/app/hub/settings/language", entrees["language"]
    assert_equal "/app/hub/settings/finances", entrees["finances"]
    assert_equal "/app/hub/settings/taxes", entrees["taxes"]
    assert_equal "/app/hub/settings/welcome-screen", entrees["welcome_screen"]
    assert_equal "/app/hub/settings/google-calendar", entrees["google"]
    assert_equal "/app/hub/settings/nova", entrees["nova"]
    assert_equal "/app/hub/settings/api-tokens", entrees["jetons"]
    assert_equal "/app/conges-scolaires", entrees["conges"]
    # Sans la lentille administratio, la tuile garde la page v1 des réglages (voir `HubReglagesVue#url_categories_financieres`).
    assert_equal "/hub_settings/finance_categories", entrees["finance_categories"]

    assert_equal "fr", s["language"]["current"]
    assert_includes s["language"]["choices"].map { |c| c["key"] }, "fr"
    assert_equal 4.0, s["finances"]["safety_months"].to_f
    assert_equal "85,00", s["finances"]["hourly_rate"]
    assert_equal "0, 6, 21", s["taxes"]["vat_rates"]
    assert_equal "0,40", s["taxes"]["mileage_rate"]
    assert_equal false, s["google_calendar"]["enabled"]
    assert s["google_calendar"].key?("account")
    assert_equal true, s["welcome_screen"]["enabled"]
    assert_equal "http://www.example.com/welcome", s["welcome_screen"]["address"]
  end

  test "simple : l'écran d'accueil éteint ne donne pas d'adresse" do
    WelcomeScreen.store!(@hub, false)
    get "#{BASE}/simple"
    assert_nil corps["hub_simple_settings"]["welcome_screen"]["address"]
  end

  test "simple : les écritures passent par /hub_settings, comme avant" do
    patch "/api/v1/hub_settings/fiscality", params: { vat_rates_text: "0, 21", mileage_rate_euros: "0,38" }, headers: MEME_ORIGINE, as: :json
    assert_response :success
    get "#{BASE}/simple"
    assert_equal "0, 21", corps["hub_simple_settings"]["taxes"]["vat_rates"]
    assert_equal "0,38", corps["hub_simple_settings"]["taxes"]["mileage_rate"]
  end

  test "finances : un taux horaire illisible, nul, négatif ou hors bornes est refusé en 422 nommé, rien n'est écrit" do
    ::Financio::Settings.update!(@hub, "reference_hourly_rate_cents" => 8500)
    [ "abc", "0", "-50", "1 250" ].each do |saisie|
      patch "/api/v1/hub_settings/finances", params: { safety_months: "3", reference_hourly_rate_euros: saisie }, headers: MEME_ORIGINE, as: :json
      assert_response :unprocessable_content, saisie
      assert_equal "invalid_hourly_rate", corps.dig("error", "code"), saisie
      assert_match "de 1 € à 1 000 €", corps.dig("error", "messages").first, saisie
      assert_equal 8500, ::Financio::Settings.reference_hourly_rate_cents(@hub.reload), saisie
    end

    patch "/api/v1/hub_settings/finances", params: { safety_months: "4,5", reference_hourly_rate_euros: "1 000" }, headers: MEME_ORIGINE, as: :json
    assert_response :success
    assert_equal 100_000, ::Financio::Settings.reference_hourly_rate_cents(@hub.reload)
    assert_equal 4.5, ::Financio::Settings.safety_months(@hub)

    patch "/api/v1/hub_settings/finances", params: { reference_hourly_rate_euros: "" }, headers: MEME_ORIGINE, as: :json
    assert_response :success
    assert_nil ::Financio::Settings.reference_hourly_rate_cents(@hub.reload), "vide : non fixé"
  end

  test "finances : le seuil de sécurité se donne par demi-mois, dans les bornes ; « abc » est refusé" do
    [ "abc", "4,3", "0", "30" ].each do |saisie|
      patch "/api/v1/hub_settings/finances", params: { safety_months: saisie }, headers: MEME_ORIGINE, as: :json
      assert_response :unprocessable_content, saisie
      assert_equal "invalid_safety_months", corps.dig("error", "code"), saisie
    end
    assert_equal 3.0, ::Financio::Settings.safety_months(@hub.reload)
  end

  test "fiscalité : retirer un taux qu'une pièce porte encore est refusé, en le nommant ; la pièce reste modifiable" do
    @hub.update!(vat_rates_text: "0, 6, 21")
    piece = @hub.expenses.create!(name: "Achat de plants (essai)", amount_excl_vat_euros: "100", vat_rate: "6", status: "paid",
                                  payment_type: "bank_transfer", invoice_date: Date.current, expense_type: "merchandise")

    patch "/api/v1/hub_settings/fiscality", params: { vat_rates_text: "0, 21" }, headers: MEME_ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid", corps.dig("error", "code")
    assert_match "le taux 6 % : 1 pièce ou produit du hub le porte encore", corps.dig("error", "messages").join(" ")
    assert_equal %w[0 6 21], @hub.reload.vat_rates
    assert piece.reload.update(name: "Achat de plants, corrigé (essai)"), piece.errors.full_messages.to_sentence

    patch "/api/v1/hub_settings/fiscality", params: { vat_rates_text: "0, 6, 12, 21" }, headers: MEME_ORIGINE, as: :json
    assert_response :success, "ajouter un taux reste libre"
  end

  test "fiscalité : retirer un taux qu'un produit de la boutique porte encore est refusé" do
    @hub.update!(vat_rates_text: "0, 6, 12, 21")
    produit = @hub.shop_products.create!(name: "Confiture de sureau (essai)", price_euros: "5", vat_rate: "12")

    patch "/api/v1/hub_settings/fiscality", params: { vat_rates_text: "0, 6, 21" }, headers: MEME_ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_match "le taux 12 % : 1 pièce ou produit du hub le porte encore", corps.dig("error", "messages").join(" ")
    assert_equal %w[0 6 12 21], @hub.reload.vat_rates
    assert produit.reload.valid?, produit.errors.full_messages.to_sentence
  end

  test "fiscalité : une virgule entre deux chiffres (« 5,5 ») est refusée plutôt que lue comme deux taux" do
    patch "/api/v1/hub_settings/fiscality", params: { vat_rates_text: "0, 5,5, 21" }, headers: MEME_ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_match "« 5,5 »", corps.dig("error", "messages").join(" ")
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
    n = corps["hub_nova_settings"]
    assert_equal [ propose.id ], n["proposals"].map { |x| x["id"] }
    assert_equal @membre.display_name, n["proposals"].first["proposed_by"]
    assert_equal [ "Horaires" ], n["skills"].map { |x| x["title"] }
    assert_includes n["skills"].first["body_html"], "9 h"
    assert_equal({ "id" => type.id, "name" => "Semisto Day (essai)" }, n["templates"].first["meeting_type"])
    assert_not_includes response.body, "Ailleurs"
    assert_equal true, n["repos"].first["has_token"]
    assert_not_includes response.body, "secret-essai"
    assert_includes n["meeting_types"].map { |t| t["name"] }, "Semisto Day (essai)"
  end

  def evenement_nova(hub:, project: nil, created_at: Time.current, input: 1000, output: 500, web_search: 0, task: nil, user: @admin)
    NovaUsageEvent.create!(hub: hub, project: project, user: user, model: NovaBrain::MODEL, task: task,
                           input_tokens: input, output_tokens: output, turns: 1, web_search_requests: web_search,
                           cost_usd: NovaPricing.cost_usd(model: NovaBrain::MODEL, input_tokens: input, output_tokens: output,
                                                          web_search_requests: web_search),
                           created_at: created_at)
  end

  test "nova_usage : la consommation du hub courant, ventilée, jamais celle d'un autre hub" do
    ici = Project.create!(hub: @hub, name: "Forêt comestible d'Yvoir (essai)", kind: "circle", creator: @admin)
    ailleurs = Project.create!(hub: @autre_hub, name: "Bosc Català (essai)", kind: "circle", creator: @admin)
    evenement_nova(hub: @hub, project: ici, web_search: 7, task: "drafting")
    evenement_nova(hub: @hub, project: ici, created_at: 2.days.ago)
    evenement_nova(hub: @autre_hub, project: ailleurs)

    get "#{BASE}/nova_usage"
    assert_response :success
    u = corps["hub_nova_usage"]
    assert_equal 2, u["total"]["count"]
    assert_equal 3000, u["total"]["total_tokens"]
    assert_equal 7, u["total"]["web_search"]
    assert_equal [ "Forêt comestible d'Yvoir (essai)" ], u["by_project"].map { |r| r["label"] }
    assert_equal 7, u["by_project"].first["web_search"]
    assert_equal [ "Rédaction d'issue" ], u["by_task"].map { |r| r["label"] }
    assert_equal [ @admin.display_name ], u["by_user"].map { |r| r["label"] }
    assert_equal 30, u["by_day"].size
    assert_equal 1500, u["peak_tokens"]
    assert_not_includes response.body, "Bosc Català"
  end

  test "nova_usage : la plage de dates filtre, s'inverse si besoin et se plafonne" do
    recent = Project.create!(hub: @hub, name: "Chantier récent (essai)", kind: "circle", creator: @admin)
    vieux = Project.create!(hub: @hub, name: "Vieux chantier (essai)", kind: "circle", creator: @admin)
    evenement_nova(hub: @hub, project: recent, created_at: 2.days.ago)
    evenement_nova(hub: @hub, project: vieux, created_at: 90.days.ago)

    get "#{BASE}/nova_usage", params: { start_date: 7.days.ago.to_date.iso8601, end_date: Date.current.iso8601 }
    u = corps["hub_nova_usage"]
    assert_equal [ "Chantier récent (essai)" ], u["by_project"].map { |r| r["label"] }
    assert_equal 8, u["by_day"].size

    get "#{BASE}/nova_usage", params: { start_date: Date.current.iso8601, end_date: 7.days.ago.to_date.iso8601 }
    assert_equal 8, corps["hub_nova_usage"]["by_day"].size, "une plage à l'envers se remet à l'endroit"

    get "#{BASE}/nova_usage", params: { start_date: "2001-01-01", end_date: Date.current.iso8601 }
    assert_equal NovaUsageReport::MAX_JOURS, corps["hub_nova_usage"]["by_day"].size

    get "#{BASE}/nova_usage", params: { start_date: "pas une date" }
    assert_response :success
    assert_equal 30, corps["hub_nova_usage"]["by_day"].size
  end

  test "api_tokens : ceux du hub seulement, sans secret ; la révocation marche, dans le hub seulement" do
    jeton = ApiToken.create!(user: @membre, hub: @hub, name: "outil (essai)")
    ailleurs = ApiToken.create!(user: @membre, hub: @autre_hub, name: "ailleurs (essai)")

    get "#{BASE}/api_tokens"
    assert_response :success
    j = corps["hub_api_tokens"]
    noms = j["tokens"].map { |x| x["name"] }
    assert_includes noms, "outil (essai)"
    assert_not_includes noms, "ailleurs (essai)"
    assert_not_includes response.body, jeton.token_digest
    ligne = j["tokens"].find { |x| x["id"] == jeton.id }
    assert_equal @membre.full_name, ligne["owner"]
    assert_equal "Jamais utilisé", ligne["last_used"]
    assert_equal false, ligne["revoked"]

    delete "#{BASE}/api_tokens/#{jeton.id}", headers: MEME_ORIGINE
    assert_response :success
    assert_equal true, corps["token"]["revoked"]
    assert jeton.reload.revoked_at.present?

    delete "#{BASE}/api_tokens/#{ailleurs.id}", headers: MEME_ORIGINE
    assert_response :not_found
    assert_nil ailleurs.reload.revoked_at
  end

  test "api_tokens : dit quand chaque jeton a servi pour la dernière fois, ou qu'il n'a jamais servi" do
    servi = ApiToken.create!(user: @membre, hub: @hub, name: "Script", scopes: %w[projecto])
    servi.update_column(:last_used_at, 3.hours.ago)
    jamais = ApiToken.create!(user: @membre, hub: @hub, name: "Jamais", scopes: %w[projecto])

    get "#{BASE}/api_tokens"
    lignes = corps["hub_api_tokens"]["tokens"].index_by { |x| x["id"] }
    assert_match(/Dernière utilisation : il y a environ 3 heures/, lignes[servi.id]["last_used"])
    assert_equal "Jamais utilisé", lignes[jamais.id]["last_used"]
  end

  test "révoquer : une requête d'une autre origine avec le cookie est refusée" do
    jeton = ApiToken.create!(user: @membre, hub: @hub, name: "outil (essai)")
    delete "#{BASE}/api_tokens/#{jeton.id}", headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden
    assert_nil jeton.reload.revoked_at
  end

  # --- Adminland (v1 `/adminland`, tableau de bord) ----------------------------

  test "adminland : les chiffres du hub, ses administrateurs par nom, le hub courant seulement" do
    Membership.find_or_create_by!(user: @membre, hub: @hub) { |m| m.role = "member" }
    Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    Project.create!(hub: @autre_hub, name: "Projet catalan", kind: "circle", creator: @admin)

    get "#{BASE}/adminland"
    assert_response :success
    a = corps["hub_adminland"]
    assert_equal @hub.id, a["hub"]["id"]
    assert_equal @hub.memberships.count, a["members_count"]
    assert_equal @hub.projects.count, a["projects_count"], "les projets d'un autre hub ne comptent pas"
    assert_includes a["admins"].map { |x| x["id"] }, @admin.id
    assert_not_includes a["admins"].map { |x| x["id"] }, @membre.id
    assert_equal a["admins"].map { |x| x["display_name"] }.sort, a["admins"].map { |x| x["display_name"] }
    assert_equal @admin.superadmin?, a["superadmin"]
    assert a["navigation"].is_a?(Array)
  end

  test "adminland : un membre non admin, 403" do
    sign_in_as @membre
    post switch_hub_path(@hub)
    get "#{BASE}/adminland"
    assert_response :forbidden
  end

  test "adminland : sans session, 401" do
    delete session_path
    get "#{BASE}/adminland"
    assert_response :unauthorized
  end
end
