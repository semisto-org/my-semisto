require "test_helper"

class ApiInterfaceGrantsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)   # admin of Wallonie
    @member = users(:two)  # member of Wallonie
    @hub = hubs(:wallonie)
    @admin_token = ApiToken.create!(user: @admin, hub: @hub, name: "admin")
    @admin_auth = { "Authorization" => "Bearer #{@admin_token.raw_token}" }
  end

  test "an admin grants a hub interface to a user (+ Event)" do
    assert_difference -> { InterfaceGrant.count } => 1, -> { Event.count } => 1 do
      post "/api/v1/interface_grants",
        params: { interface_grant: { user_id: @member.id, interface: "administratio" } },
        headers: @admin_auth
    end
    assert_response :created
    grant = InterfaceGrant.last
    assert_equal @hub.id, grant.hub_id
    assert_equal @admin.id, grant.granted_by_id
    assert_equal "interface_grant_granted", Event.last.action
    assert @member.granted?(:administratio, hub: @hub)
  end

  test "an admin can grant a grant to themselves (audit trail)" do
    post "/api/v1/interface_grants",
      params: { interface_grant: { user_id: @admin.id, interface: "conceptio" } },
      headers: @admin_auth
    assert_response :created
    assert @admin.granted?(:conceptio, hub: @hub)
  end

  # Revue de sécurité (C5) : les lentilles gelées ne s'attribuent plus, ni à
  # l'écran ni par l'API. Un admin de hub ne se fait pas bâtisseur du réseau.
  test "frozen or global interfaces are refused: 422 unknown_lens, nothing written" do
    %w[builder planto in_situ nurserio].each do |interface|
      assert_no_difference -> { InterfaceGrant.count } do
        post "/api/v1/interface_grants",
          params: { interface_grant: { user_id: @admin.id, interface: interface } },
          headers: @admin_auth
      end
      assert_response :unprocessable_content, interface
      body = JSON.parse(response.body)
      assert_equal "unknown_lens", body["error"]["code"]
      assert_equal InterfaceGrant::GERABLES_DEPUIS_LE_HUB, body["error"]["allowed"]
    end
  end

  test "a legacy planto grant governed by this hub can still be revoked" do
    grant = InterfaceGrant.create!(user: @member, interface: "planto", source_hub: @hub, granted_by: @admin)
    delete "/api/v1/interface_grants/#{grant.id}", headers: @admin_auth
    assert_response :no_content
    assert_not InterfaceGrant.exists?(grant.id)
  end

  test "a non-admin token cannot manage grants" do
    member_token = ApiToken.create!(user: @member, hub: @hub, name: "member")
    post "/api/v1/interface_grants",
      params: { interface_grant: { user_id: @member.id, interface: "administratio" } },
      headers: { "Authorization" => "Bearer #{member_token.raw_token}" }
    assert_response :forbidden
    assert_equal 0, InterfaceGrant.count
  end

  test "an admin revokes a grant (+ Event)" do
    grant = InterfaceGrant.create!(user: @member, interface: "administratio", hub: @hub, granted_by: @admin)
    assert_difference -> { InterfaceGrant.count } => -1, -> { Event.count } => 1 do
      delete "/api/v1/interface_grants/#{grant.id}", headers: @admin_auth
    end
    assert_response :no_content
    assert_equal "interface_grant_revoked", Event.last.action
  end

  test "index lists grants governed by the current hub" do
    InterfaceGrant.create!(user: @member, interface: "administratio", hub: @hub, granted_by: @admin)
    get "/api/v1/interface_grants", headers: @admin_auth
    assert_response :success
    body = JSON.parse(response.body)
    assert body["interface_grants"].any? { |g| g["interface"] == "administratio" }
  end
end
