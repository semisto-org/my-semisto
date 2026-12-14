require "test_helper"

# v2 (C6) : l'organisation du hub dans les Réglages en React (pôles, outils,
# catégories de messages, types de réunion). Les lectures sont neuves ; les
# écritures sont celles de l'API existante, et chacune reste bornée au hub :
# un objet d'un autre hub est un 404, jamais une écriture.
class ApiMyHubReglagesOrganisationTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/reglages".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def corps = JSON.parse(response.body)

  test "un membre non admin : 403 sur chaque lecture" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    %w[poles outils categories-messages types-reunion].each do |ecran|
      get "#{BASE}/#{ecran}"
      assert_response :forbidden, ecran
    end
  end

  test "la navigation mène aux écrans v2 de l'organisation" do
    get "#{BASE}/poles"
    entrees = corps["hub_reglages_poles"]["navigation"].flat_map { |g| g["entrees"] }.to_h { |e| [ e["cle"], e["url"] ] }
    assert_equal "/app/hub/reglages/poles", entrees["poles"]
    assert_equal "/app/hub/reglages/outils", entrees["outils"]
    assert_equal "/app/hub/reglages/categories-messages", entrees["categories_messages"]
    assert_equal "/app/hub/reglages/types-reunion", entrees["types_reunion"]
  end

  test "la tuile des catégories financières : l'écran complet de l'Administratif avec la lentille administratio, l'écran des Réglages sans elle" do
    InterfaceGrant.where(user: @admin, interface: "administratio", hub: @hub).delete_all
    get "#{BASE}/poles"
    entrees = corps["hub_reglages_poles"]["navigation"].flat_map { |g| g["entrees"] }.to_h { |e| [ e["cle"], e["url"] ] }
    assert_equal "/app/hub/reglages/categories-financieres", entrees["finance_categories"]

    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub, granted_by: @admin)
    get "#{BASE}/poles"
    entrees = corps["hub_reglages_poles"]["navigation"].flat_map { |g| g["entrees"] }.to_h { |e| [ e["cle"], e["url"] ] }
    assert_equal "/app/administratif/categories", entrees["finance_categories"]
  end

  test "Pôles : créés d'office, avec leurs règles et ce qui se retire" do
    get "#{BASE}/poles"
    assert_response :success
    poles = corps["hub_reglages_poles"]["poles"]
    assert_equal @hub.poles.count, poles.size
    assert poles.size.positive?
    pole = @hub.poles.order(:position).first
    regle = @hub.contribution_rules.create!(pole: pole, rate_percent: 30, effective_from: Date.new(2026, 1, 1), created_by: @admin)

    get "#{BASE}/poles"
    ligne = corps["hub_reglages_poles"]["poles"].find { |p| p["id"] == pole.id }
    assert_equal [ { "id" => regle.id, "taux" => 30, "taux_pole" => 70, "a_partir_du" => "2026-01-01", "retirable" => true } ], ligne["regles"]
  end

  test "Pôles : un pôle ou une règle d'un autre hub ne s'écrit pas d'ici" do
    @autre_hub.ensure_default_poles!
    etranger = @autre_hub.poles.first
    patch "/api/v1/hub_settings/poles/#{etranger.id}", params: { label: "Piraté" }, headers: MEME_ORIGINE
    assert_response :not_found
    assert_not_equal "Piraté", etranger.reload.label

    assert_no_difference -> { ContributionRule.count } do
      post "/api/v1/hub_settings/poles/#{etranger.id}/contribution_rules", params: { rate_percent: 10, effective_from: "2026-01-01" }, headers: MEME_ORIGINE
    end
    assert_response :not_found
    regle = @autre_hub.contribution_rules.create!(pole: etranger, rate_percent: 20, effective_from: Date.new(2026, 1, 1), created_by: @admin)
    assert_no_difference -> { ContributionRule.count } do
      delete "/api/v1/hub_settings/poles/#{etranger.id}/contribution_rules/#{regle.id}", headers: MEME_ORIGINE
    end
    assert_response :not_found
  end

  test "Outils : nom, défaut, bascule et usage, comme la v1" do
    @hub.rename_tool!("message_board", "Annonces")
    @hub.disable_tool!("campfire")
    get "#{BASE}/outils"
    assert_response :success
    outils = corps["hub_reglages_outils"]["outils"].index_by { |o| o["cle"] }
    assert_equal Tool::KINDS, corps["hub_reglages_outils"]["outils"].map { |o| o["cle"] }
    assert_equal "Annonces", outils["message_board"]["nom"]
    assert_equal "Annonces", outils["message_board"]["nom_personnalise"]
    assert_equal false, outils["campfire"]["actif"]
    assert outils["campfire"]["consequence"].present?
    assert_equal false, outils["palette"]["basculable"]
    assert_nil outils["palette"]["projets"]
  end

  # Les règles que portait la page v1 des outils (`hub_settings_tools_test`), lues sur ce que
  # l'écran React affiche : le nom d'origine de chaque type, la bascule et son compteur d'usage
  # pour les types basculables seulement, la conséquence qui déborde du projet quand il y en a une.
  test "Outils : nom d'origine partout, bascule et compteur pour les basculables, conséquences nommées" do
    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    projet.install_tool!(kind: "card_table", creator: @admin)
    @hub.rename_tool!("campfire", "Le feu de camp")

    get "#{BASE}/outils"
    outils = corps["hub_reglages_outils"]["outils"].index_by { |o| o["cle"] }

    Tool::KINDS.each do |kind|
      assert_equal @hub.default_tool_name_for(kind), outils[kind]["nom_defaut"], "nom d'origine de #{kind}"
    end
    assert_equal "Le feu de camp", outils["campfire"]["nom_personnalise"], "le nom personnalisé revient dans le champ"
    assert_nil outils["vault"]["nom_personnalise"]

    Tool.togglable_kinds.each do |kind|
      assert_equal true, outils[kind]["basculable"], "bascule manquante pour #{kind}"
      assert_kind_of Integer, outils[kind]["projets"], "compteur manquant pour #{kind}"
    end
    Tool::UNINSTALLABLE_KINDS.each do |kind|
      assert_equal false, outils[kind]["basculable"], "#{kind} ne porte pas de bascule"
      assert_nil outils[kind]["projets"]
    end

    attendu = @hub.projects_using_tool_counts.fetch("card_table", 0)
    assert attendu.positive?, "le projet qu'on vient d'outiller doit compter"
    assert_equal attendu, outils["card_table"]["projets"]

    assert outils["schedule"]["consequence"].present?
    assert outils["campfire"]["consequence"].present?
    assert_nil outils["card_table"]["consequence"], "un outil sans conséquence hors projet n'en invente pas"
    assert_equal true, outils["card_table"]["actif"], "card_table est actif par défaut"
  end

  test "Catégories financières : la liste ordonnée du hub, avec le côté et l'état, sans la lentille administratio" do
    InterfaceGrant.where(user: @admin, interface: "administratio", hub: @hub).delete_all
    @hub.finance_categories.destroy_all
    @hub.add_finance_category!(label: "Loyer", kind: "expense")
    desactivee = @hub.add_finance_category!(label: "Ventes de plants", kind: "revenue")
    desactivee.update!(enabled: false)
    @autre_hub.add_finance_category!(label: "Catégorie de l'autre hub", kind: "both")

    get "#{BASE}/categories-financieres"
    assert_response :success
    c = corps["hub_reglages_categories_financieres"]
    assert_equal [ [ "Loyer", "expense" ], [ "Ventes de plants", "revenue" ] ], c["categories"].map { |x| [ x["libelle"], x["cote"] ] }
    assert_equal [ true, false ], c["categories"].map { |x| x["actif"] }
    assert_equal FinanceCategory::KINDS, c["cotes"]
    assert_equal "/app/hub/reglages/categories-financieres", c["navigation"].flat_map { |g| g["entrees"] }.find { |e| e["cle"] == "finance_categories" }["url"]
  end

  test "Catégories financières : un membre non admin a un 403, et les écritures restent celles de /hub_settings" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get "#{BASE}/categories-financieres"
    assert_response :forbidden
  end

  test "Catégories de messages : la liste du hub et les cinq d'origine" do
    get "#{BASE}/categories-messages"
    c = corps["hub_reglages_categories"]
    assert_equal false, c["personnalisees"]
    assert_equal 5, c["origine"].size
    @hub.replace_message_categories!([ { name: "Annonces", emoji: "📣" } ])
    get "#{BASE}/categories-messages"
    c = corps["hub_reglages_categories"]
    assert c["personnalisees"]
    assert_equal [ { "emoji" => "📣", "name" => "Annonces" } ], c["categories"]
  end

  test "Types de réunion : liens dans l'ordre, réunions comptées, rien d'un autre hub" do
    type = @hub.meeting_types.create!(name: "Semisto Day", description: "La réunion mensuelle")
    type.links.create!(label: "Dossier", url: "/projects")
    type.links.create!(label: "Visio", url: "https://visio.exemple.org/semisto")
    @autre_hub.meeting_types.create!(name: "Ailleurs")

    get "#{BASE}/types-reunion"
    assert_response :success
    types = corps["hub_reglages_types_reunion"]["types"]
    assert_equal [ "Semisto Day" ], types.map { |t| t["nom"] }
    assert_equal %w[Dossier Visio], types.first["liens"].map { |l| l["libelle"] }
    assert_equal [ true, false ], types.first["liens"].map { |l| l["interne"] }
    assert_equal 0, types.first["reunions"]
  end

  test "Types de réunion : un type ou un lien d'un autre hub ne s'écrit pas d'ici" do
    etranger = @autre_hub.meeting_types.create!(name: "Ailleurs")
    lien = etranger.links.create!(label: "A", url: "/a")
    etranger.links.create!(label: "B", url: "/b")
    patch "/api/v1/meeting_types/#{etranger.id}", params: { meeting_type: { name: "Piraté" } }, headers: MEME_ORIGINE
    assert_response :not_found
    patch "/api/v1/meeting_types/#{etranger.id}/links/#{lien.id}/move", params: { direction: "down" }, headers: MEME_ORIGINE
    assert_response :not_found
    assert_no_difference -> { MeetingType.count } do
      delete "/api/v1/meeting_types/#{etranger.id}", headers: MEME_ORIGINE
    end
    assert_response :not_found
    assert_equal "Ailleurs", etranger.reload.name
  end
end
