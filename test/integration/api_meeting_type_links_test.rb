require "test_helper"

# ISC-1569 — les « Liens utiles » par l'API : lus avec le type, écrits par la
# route imbriquée (admins du hub), mêmes refus qu'à l'écran, isolation stricte.
class ApiMeetingTypeLinksTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Design Morning")
    @admin = { "Authorization" => "Bearer #{ApiToken.create!(user: users(:one), hub: @hub, name: "cli-admin").raw_token}" }
    @membre = { "Authorization" => "Bearer #{ApiToken.create!(user: users(:two), hub: @hub, name: "cli-membre").raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "les liens voyagent avec le type, dans l'ordre, index et détail" do
    @type.links.create!(label: "Dossier", url: "https://drive.google.com/x")
    @type.links.create!(label: "Projet", url: "/projects/1")

    get "/api/v1/meeting_types", headers: @membre
    assert_response :success
    liens = json["meeting_types"].first["links"]
    assert_equal %w[Dossier Projet], liens.map { |l| l["label"] }
    assert_equal [ false, true ], liens.map { |l| l["internal"] }
    assert_equal %w[id label url position internal].sort, liens.first.keys.sort

    get "/api/v1/meeting_types/#{@type.id}", headers: @membre
    assert_equal %w[Dossier Projet], json.dig("meeting_type", "links").map { |l| l["label"] }
  end

  test "un admin ajoute, corrige, déplace et retire" do
    post "/api/v1/meeting_types/#{@type.id}/links", headers: @admin,
         params: { link: { label: "Dossier", url: "https://drive.google.com/x" } }, as: :json
    assert_response :created
    premier = json.dig("link", "id")
    post "/api/v1/meeting_types/#{@type.id}/links", headers: @admin, params: { label: "Projet", url: "/projects/1" }, as: :json
    assert_response :created
    second = json.dig("link", "id")

    patch "/api/v1/meeting_types/#{@type.id}/links/#{premier}", headers: @admin, params: { link: { label: "Drive" } }, as: :json
    assert_response :success
    assert_equal "Drive", json.dig("link", "label")

    patch "/api/v1/meeting_types/#{@type.id}/links/#{second}/move", headers: @admin, params: { direction: "up" }, as: :json
    assert_response :success
    assert json["moved"]
    assert_equal %w[Projet Drive], json["links"].map { |l| l["label"] }

    patch "/api/v1/meeting_types/#{@type.id}/links/#{second}/move", headers: @admin, params: { direction: "up" }, as: :json
    assert_not json["moved"], "déjà en tête"

    delete "/api/v1/meeting_types/#{@type.id}/links/#{premier}", headers: @admin
    assert_response :no_content
    assert_equal [ second ], @type.links.reload.map(&:id)
  end

  test "une adresse dangereuse est refusée en 422" do
    post "/api/v1/meeting_types/#{@type.id}/links", headers: @admin,
         params: { link: { label: "Piège", url: "javascript:alert(1)" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal 0, @type.links.count
  end

  test "un membre non admin ne peut pas écrire" do
    post "/api/v1/meeting_types/#{@type.id}/links", headers: @membre,
         params: { link: { label: "X", url: "/x" } }, as: :json
    assert_response :forbidden
    assert_equal 0, @type.links.count
  end

  test "un type d'un autre hub est un 404" do
    etranger = hubs(:catalunya).meeting_types.create!(name: "Mañana")
    post "/api/v1/meeting_types/#{etranger.id}/links", headers: @admin, params: { link: { label: "X", url: "/x" } }, as: :json
    assert_response :not_found
    assert_equal 0, etranger.links.count
  end

  test "l'OpenAPI servi documente la lecture et l'écriture" do
    get "/api/v1/openapi", headers: @membre
    assert_response :success
    doc = json
    assert doc.dig("paths", "/meeting_types/{meeting_type_id}/links", "post").present?
    assert doc.dig("paths", "/meeting_types/{meeting_type_id}/links/{id}", "patch").present?
    assert doc.dig("paths", "/meeting_types/{meeting_type_id}/links/{id}", "delete").present?
    assert doc.dig("paths", "/meeting_types/{meeting_type_id}/links/{id}/move", "patch").present?
    assert doc.dig("components", "schemas", "MeetingType", "properties", "links").present?
    assert_equal %w[id internal label position url], doc.dig("components", "schemas", "MeetingTypeLink", "properties").keys.sort
  end
end
