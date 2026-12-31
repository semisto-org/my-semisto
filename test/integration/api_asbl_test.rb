require "test_helper"

# ISC-438 — l'adhésion ASBL par l'API, réservée aux admins du hub.
class ApiAsblTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_by(user: @user, hub: @hub)&.update!(role: "admin")
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = Structure.find_or_create_by!(hub: @hub, name: "Semisto ASBL") { |s| s.default = true }
    member = Member.create!(name: "Ana Adhérente", email: "ana-asbl@exemple.org")
    @enrollment = MemberEnrollment.create!(hub: @hub, member: member, status: "active",
                                           membership_type: "adherent", joined_on: Date.new(2026, 1, 1),
                                           structure: @structure)
    @fee = MembershipFee.create!(hub: @hub, member_enrollment: @enrollment, structure: @structure,
                                 starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                 amount_cents: 4200, status: "pending", source: "paid_manual")
  end

  test "fees : lister, filtrer, marquer payé par le geste du modèle" do
    get "/api/v1/asbl/fees?status=pending", headers: @auth
    assert_response :success
    fee = JSON.parse(response.body)["fees"].find { |f| f["id"] == @fee.id }
    assert_equal "Ana Adhérente", fee["member"]
    assert_equal 4200, fee["amount_cents"]

    post "/api/v1/asbl/fees/#{@fee.id}/mark_paid", headers: @auth
    assert_response :success
    assert_equal "paid", @fee.reload.status
    assert @fee.paid_at.present?
  end

  test "assemblies et effectif_requests répondent" do
    GeneralAssembly.create!(hub: @hub, structure: @structure, held_on: Date.new(2026, 6, 15), title: "AG 2026")
    FullMemberRequest.create!(hub: @hub, member_enrollment: @enrollment, status: "pending", motivation: "Je veux m'engager")

    get "/api/v1/asbl/assemblies", headers: @auth
    assert(JSON.parse(response.body)["assemblies"].any? { |a| a["title"] == "AG 2026" })
    get "/api/v1/asbl/full_member_requests?status=pending", headers: @auth
    assert_equal 1, JSON.parse(response.body)["full_member_requests"].size
  end

  test "un membre non-admin reste dehors (403)" do
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    Membership.find_by(user: other, hub: @hub).update_column(:role, "member")
    token = ApiToken.create!(user: other, hub: @hub, name: "nu")
    get "/api/v1/asbl/fees", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end
end
