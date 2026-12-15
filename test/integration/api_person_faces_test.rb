require "test_helper"

# v2, les visages du hub : GET /api/v1/people/faces. Ce que ce banc gèle : les
# personnes du hub courant, avec ce que la fiche montre déjà (nom, prénom
# affiché, chemin de l'avatar ou null), rien de plus ; rien d'un autre hub.
class ApiPersonFacesTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @moi, hub: @hub)
    @avec = User.create!(email_address: "visage-avec@exemple.org", password: "secret123!", first_name: "Camille", last_name: "Visage")
    @sans = User.create!(email_address: "visage-sans@exemple.org", password: "secret123!", first_name: "Noa", last_name: "Sansphoto")
    @ailleurs = User.create!(email_address: "visage-ailleurs@exemple.org", password: "secret123!", first_name: "Iris", last_name: "Ailleurs")
    Membership.find_or_create_by!(user: @avec, hub: @hub)
    Membership.find_or_create_by!(user: @sans, hub: @hub)
    [ @avec, @ailleurs ].each do |u|
      u.avatar.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")), filename: "avatar.png", content_type: "image/png")
    end
    sign_in_as @moi
  end

  def visages
    get "/api/v1/people/faces", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    JSON.parse(response.body)["faces"]
  end

  test "une personne du hub avec photo : nom, prénom affiché et chemin de l'avatar" do
    v = visages.find { |f| f["id"] == @avec.id }
    assert v, "la personne avec photo doit figurer"
    assert_equal "Camille Visage", v["name"]
    assert_equal "Camille", v["display_name"]
    assert_match %r{\A/rails/active_storage/}, v["avatar_url"]
    assert_equal %w[avatar_url display_name id name], v.keys.sort
  end

  test "une personne du hub sans photo figure sans avatar, pour qu'un prénom partagé reste ambigu" do
    v = visages.find { |f| f["id"] == @sans.id }
    assert v
    assert_nil v["avatar_url"]
  end

  test "personne d'un autre hub" do
    assert_not_includes visages.map { |f| f["id"] }, @ailleurs.id
  end

  test "sans session, rien" do
    reset!
    get "/api/v1/people/faces", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :unauthorized
  end
end
