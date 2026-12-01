require "test_helper"

class ApiMembersTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)   # admin of Wallonie
    @member_user = users(:two) # member of Wallonie
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @admin, hub: @hub, name: "admin")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
  end

  test "lists global members" do
    get "/api/v1/members", headers: @auth
    assert_response :success
    assert JSON.parse(response.body)["members"].any?
  end

  test "an admin creates a global member" do
    assert_difference -> { Member.count } => 1 do
      post "/api/v1/members",
        params: { member: { email: "new@example.com", name: "New", locale: "fr" } }, headers: @auth
    end
    assert_response :created
  end

  test "a non-admin token cannot create a member" do
    member_token = ApiToken.create!(user: @member_user, hub: @hub, name: "member")
    post "/api/v1/members",
      params: { member: { email: "x@example.com", locale: "fr" } },
      headers: { "Authorization" => "Bearer #{member_token.raw_token}" }
    assert_response :forbidden
  end

  # --- Enrollments : isolation par hub (ISC-207) ----------------------------

  test "enrollments are isolated to the current hub" do
    get "/api/v1/member_enrollments", headers: @auth # token hub = wallonie
    assert_response :success
    ids = JSON.parse(response.body)["member_enrollments"].map { |e| e["id"] }
    assert_includes ids, member_enrollments(:one_wallonie).id
    assert_not_includes ids, member_enrollments(:one_catalunya).id
  end

  test "an admin enrolls a member in their hub" do
    m = Member.create!(email: "enroll@example.com", locale: "fr")
    assert_difference -> { MemberEnrollment.where(hub: @hub).count } => 1 do
      post "/api/v1/member_enrollments",
        params: { member_enrollment: { member_id: m.id } }, headers: @auth
    end
    assert_response :created
  end
end
