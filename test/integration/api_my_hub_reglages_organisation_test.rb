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
