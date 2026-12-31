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

  # v2 : l'écran Gouvernance est en React (`/app/administration/governance`, lu par
  # `/api/v1/my/administration/governance`, vérifié dans api_my_administration_governance_test.rb).
  # Les adresses v1 y mènent, avec la structure ; le registre PDF reste un fichier du serveur.
  test "l'adresse v1 de la gouvernance mène à l'écran React, avec la structure" do
    get administratio_governance_path
    assert_redirected_to "/app/administration/governance?structure_id=#{@structure.id}"

    get administratio_governance_path(structure_id: @structure.id)
    assert_redirected_to "/app/administration/governance?structure_id=#{@structure.id}"
  end

  test "inscrire ou corriger un mandat ouvre le tiroir de l'écran React ; un admin seulement" do
    get new_administratio_board_mandate_path(structure_id: @structure.id)
    assert_redirected_to "/app/administration/governance?record=new&structure_id=#{@structure.id}"

    mandate = @hub.board_mandates.create!(structure: @structure, full_name: "Maëlle Trésorière", role: "tresorier", starts_on: 2.months.ago.to_date)
    get edit_administratio_board_mandate_path(mandate)
    assert_redirected_to "/app/administration/governance?record=#{mandate.id}&structure_id=#{@structure.id}"

    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    get new_administratio_board_mandate_path(structure_id: @structure.id)
    assert_redirected_to "/app/administration/governance?structure_id=#{@structure.id}"
    assert_equal I18n.t("flash.tenancy.admins_only"), flash[:alert]
  end

  test "les formulaires v1 déjà ouverts écrivent encore, et reviennent à l'écran React" do
    post administratio_board_mandates_path, params: { board_mandate: {
      structure_id: @structure.id, full_name: "Maëlle Trésorière", role: "tresorier", starts_on: 2.months.ago.to_date, ends_on: 1.month.from_now.to_date } }
    mandate = @hub.board_mandates.last
    assert_redirected_to "/app/administration/governance?structure_id=#{@structure.id}"

    patch administratio_board_mandate_path(mandate), params: { board_mandate: { ended_on: Date.current } }
    assert_equal Date.current, mandate.reload.ended_on

    patch administratio_board_mandate_path(mandate), params: { board_mandate: { full_name: "" } }
    assert_redirected_to "/app/administration/governance?record=#{mandate.id}&structure_id=#{@structure.id}"
    assert_predicate flash[:alert], :present?, "le refus se lit sur l'écran React"
    refusal = flash[:alert]

    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    follow_redirect!
    assert_response :success
    meta = Nokogiri::HTML(response.body).at_css('meta[name="flash-alert"]')
    assert meta, "la page de l'app reçoit le refus"
    assert_equal refusal, meta["content"]

    SpaController.html_path = html_before

    post confirm_ubo_administratio_governance_path(structure_id: @structure.id), params: { confirmed_on: Date.current }
    assert_equal Date.current, @structure.reload.ubo_confirmed_on
    assert_redirected_to "/app/administration/governance?structure_id=#{@structure.id}"

    delete administratio_board_mandate_path(mandate)
    assert_not BoardMandate.exists?(mandate.id)
  end

  test "un membre non admin n'écrit ni mandat ni confirmation UBO" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    post administratio_board_mandates_path, params: { board_mandate: { full_name: "X", starts_on: Date.current } }
    assert_equal 0, @hub.board_mandates.count
    post confirm_ubo_administratio_governance_path
    assert_nil @structure.reload.ubo_confirmed_on
  end

  test "le registre des membres : domicile saisi sur sa fiche, sortie datée, PDF" do
    enrollment = MemberEnrollment.enroll!(hub: @hub, email: "zoe@example.org", name: "Zoé Effective", membership_type: "effectif")
    get edit_registry_administratio_member_path(enrollment)
    assert_redirected_to "/app/administration/members?intent=registry&record=#{enrollment.id}"
    patch update_registry_administratio_member_path(enrollment),
          params: { member_enrollment: { address: "Rue des Sources 4\n5530 Yvoir", left_on: "", leave_reason: "" } }
    assert_equal "Rue des Sources 4\n5530 Yvoir", enrollment.member.reload.address

    patch update_registry_administratio_member_path(enrollment), params: { member_enrollment: { left_on: Date.current, leave_reason: "" } }
    assert_response :unprocessable_content
    patch update_registry_administratio_member_path(enrollment), params: { member_enrollment: { left_on: Date.current, leave_reason: "demission" } }
    assert_equal "demission", enrollment.reload.leave_reason

    get registry_administratio_governance_path(structure_id: @structure.id)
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
