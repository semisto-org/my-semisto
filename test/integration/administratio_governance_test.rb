require "test_helper"

# Audit comptable 2026-10-20 (priorité 4) — l'écran Gouvernance : conseil
# d'administration, registre UBO, registre des membres ; et le même par l'API.
class AdministratioGovernanceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
  end

  test "un admin inscrit un mandat, le voit avec ses alertes, puis le clôt" do
    get administratio_governance_path
    assert_response :success
    assert_select "[data-testid=governance-board-empty]"
    assert_select "[data-testid=governance-ubo][data-status=never]"

    get new_administratio_board_mandate_path(structure_id: @structure.id)
    assert_response :success
    post administratio_board_mandates_path, params: { board_mandate: {
      structure_id: @structure.id, full_name: "Maëlle Trésorière", role: "tresorier", starts_on: 2.months.ago.to_date, ends_on: 1.month.from_now.to_date } }
    mandate = @hub.board_mandates.last
    assert_redirected_to administratio_governance_path(structure_id: @structure.id)
    follow_redirect!
    assert_select "[data-testid=board-mandate]", text: /Maëlle Trésorière/
    assert_select "[data-testid=mandate-alert][data-alert=to_publish]"
    assert_select "[data-testid=mandate-alert][data-alert=expiring]"
    assert_select "[data-testid=governance-ubo][data-status=never]"

    patch administratio_board_mandate_path(mandate), params: { board_mandate: { ended_on: Date.current } }
    follow_redirect!
    assert_select "[data-testid=governance-past-mandates]", text: /Maëlle Trésorière/

    post confirm_ubo_administratio_governance_path(structure_id: @structure.id), params: { confirmed_on: Date.current }
    assert_equal Date.current, @structure.reload.ubo_confirmed_on
    follow_redirect!
    assert_select "[data-testid=governance-ubo][data-status=ok]"

    delete administratio_board_mandate_path(mandate)
    assert_not BoardMandate.exists?(mandate.id)
  end

  test "un membre non admin lit la gouvernance sans pouvoir l'écrire" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    get administratio_governance_path
    assert_response :success
    assert_select "[data-testid=board-mandate-new]", count: 0
    assert_select "[data-testid=ubo-confirm-form]", count: 0
    post administratio_board_mandates_path, params: { board_mandate: { full_name: "X", starts_on: Date.current } }
    assert_equal 0, @hub.board_mandates.count
    post confirm_ubo_administratio_governance_path
    assert_nil @structure.reload.ubo_confirmed_on
  end

  test "le registre des membres : domicile manquant, sortie datée, PDF" do
    enrollment = MemberEnrollment.enroll!(hub: @hub, email: "zoe@example.org", name: "Zoé Effective", membership_type: "effectif")
    get administratio_governance_path
    assert_select "[data-testid=register-missing-address]", text: /Zoé Effective/
    assert_select "[data-testid=register-pdf]", text: "Registre des membres (PDF)"

    get edit_registry_administratio_member_path(enrollment)
    assert_response :success
    patch update_registry_administratio_member_path(enrollment),
          params: { member_enrollment: { address: "Rue des Sources 4\n5530 Yvoir", left_on: "", leave_reason: "" } }
    assert_equal "Rue des Sources 4\n5530 Yvoir", enrollment.member.reload.address
    get administratio_governance_path
    assert_select "[data-testid=register-missing-address]", count: 0

    patch update_registry_administratio_member_path(enrollment), params: { member_enrollment: { left_on: Date.current, leave_reason: "" } }
    assert_response :unprocessable_content
    patch update_registry_administratio_member_path(enrollment), params: { member_enrollment: { left_on: Date.current, leave_reason: "demission" } }
    assert_equal "demission", enrollment.reload.leave_reason

    get registre_administratio_governance_path(structure_id: @structure.id)
    assert_response :success
    assert_equal "application/pdf", response.media_type
  end

  test "l'API : mandats, registre, confirmation UBO" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "gouvernance", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    post "/api/v1/administratio/mandates", headers: auth, as: :json,
         params: { structure_id: @structure.id, full_name: "Michael Brasseur", role: "president", starts_on: "2024-06-01", published_on: "2024-06-20" }
    assert_response :created
    id = response.parsed_body.dig("board_mandate", "id")
    get "/api/v1/administratio/mandates", headers: auth, params: { current: true }
    assert_equal [ "Michael Brasseur" ], response.parsed_body["board_mandates"].map { |m| m["full_name"] }
    patch "/api/v1/administratio/mandates/#{id}", headers: auth, as: :json, params: { ended_on: "2026-01-31" }
    assert_equal false, response.parsed_body.dig("board_mandate", "current")

    patch "/api/v1/administratio/structures/#{@structure.id}", headers: auth, as: :json, params: { ubo_confirmed_on: "2025-12-15" }
    assert_equal "changed", response.parsed_body.dig("structure", "ubo_status")

    enrollment = MemberEnrollment.enroll!(hub: @hub, email: "api@example.org", name: "Api", membership_type: "effectif")
    patch "/api/v1/administratio/members/#{enrollment.id}/update_registry", headers: auth, as: :json,
          params: { address: "Rue 1, 5000 Namur", left_on: "2026-09-30", leave_reason: "exclusion" }
    assert_response :success
    assert_equal [ "Rue 1, 5000 Namur", "exclusion" ], response.parsed_body["member_enrollment"].values_at("address", "leave_reason")

    get "/api/v1/administratio/governance/registry", headers: auth, params: { structure_id: @structure.id }
    assert_equal "application/pdf", response.media_type

    delete "/api/v1/administratio/mandates/#{id}", headers: auth
    assert_response :no_content
  end
end
