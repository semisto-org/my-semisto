require "test_helper"

# 2026-11-03 — les missions des Food Forest Heroes en lecture par jeton : les
# missions publiques du hub du jeton ; les archivées pour un admin seulement.
class ApiMissionsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @open = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, category: "nursery_school", duration_kind: "role", hours_envelope: 4)
    @open.outcomes.create!(title: "Un inventaire par mois")
    @open.interests.create!(member: members(:two_member), note: "Libre le samedi")
    @archived = Mission.create!(hub: @hub, title: "Ancienne mission", places: 1, status: "archived")
  end

  def request_headers(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "un membre lit les missions publiques, avec leurs détails" do
    get "/api/v1/missions", headers: request_headers(users(:two))
    assert_response :success
    assert_equal [ "Tenir la grainothèque" ], json["missions"].map { _1["title"] }
    assert_equal 1, json["missions"].first["interested_count"]

    get "/api/v1/missions/#{@open.id}", headers: request_headers(users(:two))
    assert_equal [ "Un inventaire par mois" ], json["mission"]["outcomes"].map { _1["title"] }
    assert_equal "Libre le samedi", json["mission"]["interests"].first["note"]
    get "/api/v1/missions/#{@archived.id}", headers: request_headers(users(:two))
    assert_response :not_found
  end

  test "un admin du hub lit aussi les archivées" do
    get "/api/v1/missions", params: { status: "archived" }, headers: request_headers(users(:one))
    assert_equal [ "Ancienne mission" ], json["missions"].map { _1["title"] }
  end

  # 2026-11-04 — Michael : l'affiche A3 se fait dans Claude par le MCP, plus
  # dans l'interface. L'API livre donc les octets : couverture, écusson, chantier.
  test "le détail livre la couverture, l'écusson et le chantier pour faire une affiche" do
    image = -> { Rack::Test::UploadedFile.new(file_fixture("avatar.png"), "image/png") }
    @open.assign_rows(photos: { "a" => { "image" => image.call, "caption" => "Photo : Freepik" } })
    @open.save!
    @open.crest.attach(io: file_fixture("avatar.png").open, filename: "ecusson.png", content_type: "image/png")

    get "/api/v1/missions/#{@open.id}", headers: request_headers(users(:two))
    mission = json["mission"]
    assert_equal "Pépinière-école", mission["category_label"]
    assert_equal "Photo : Freepik", mission["photos"].first["caption"]
    assert_match %r{/rails/active_storage/blobs/}, mission["photos"].first["file"]["download_url"]
    assert_equal "ecusson.png", mission["crest"]["filename"]
    assert_match %r{/missions/#{@open.id}\z}, mission["url"]
  end

  test "l'affiche A3 n'est plus une page de My Semisto" do
    actions = Rails.application.routes.routes.map { _1.defaults.values_at(:controller, :action) }
    assert_not_includes actions, [ "my_semisto/missions", "print" ]
  end
end
