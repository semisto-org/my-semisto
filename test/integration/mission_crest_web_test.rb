require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 7 : le geste « Générer l'écusson »,
# réservé aux admins, et sa clé absente dite en clair.
class MissionCrestWebTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @mission = Mission.create!(hub: hubs(:wallonie), title: "Tenir la grainothèque", places: 1)
    @old_key = ENV["MAGNIFIC_API_KEY"]
  end

  teardown do
    ENV["MAGNIFIC_API_KEY"] = @old_key
    MySemisto::AuthThrottle.reset!
  end

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  test "sans clé, l'admin lit qu'elle manque et rien ne part" do
    ENV.delete("MAGNIFIC_API_KEY")
    sign_in_portal(members(:one_member))
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-crest-no-key]", text: /MAGNIFIC_API_KEY/
    post "/my/missions/#{@mission.id}/crest"
    assert_match "MAGNIFIC_API_KEY", flash[:alert]
    assert_nil @mission.reload.crest_status
  end

  test "avec la clé, l'admin lance la génération ; un membre ne le peut pas" do
    ENV["MAGNIFIC_API_KEY"] = "test"
    fake = Object.new
    def fake.start(_prompt) = "task-9"
    stub_singleton(Magnific::Client, :new, ->(**) { fake }) do
      sign_in_portal(members(:two_member))
      post "/my/missions/#{@mission.id}/crest"
      assert_response :not_found

      sign_in_portal(members(:one_member))
      post "/my/missions/#{@mission.id}/crest"
    end
    assert_equal [ "pending", "task-9" ], [ @mission.reload.crest_status, @mission.crest_task_id ]
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-crest-pending]"
  end
end
