require "test_helper"

class ApiRegistrationsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Formation taille", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @token = ApiToken.create!(user: @user, hub: @hub, name: "Site web")
    @headers = { "Authorization" => "Bearer #{@token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
  end

  test "the website registers a participant via the API" do
    assert_difference [ -> { Participant.count }, -> { Contact.count } ], 1 do
      post "/api/v1/registrations",
           params: { participant_list_id: @list.id, registration: { first_name: "Inès", last_name: "Martin", email: "ines@example.com" } },
           headers: @headers, as: :json
    end
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal "registered", body["status"]
    assert_equal "ines@example.com", body.dig("contact", "email")

    participant = Participant.order(:created_at).last
    assert_equal "form", participant.source

    # Epic #355 P6 — l'inscription via l'API privée n'ouvre PLUS l'accès My Semisto :
    # le gate est l'adhésion ASBL, qui ne naît que de l'opt-in au 1er paiement (P4).
    member = Member.find_by(email: "ines@example.com")
    assert member.nil? || !member.asbl_member?,
      "l'inscription API ne crée aucune adhésion ASBL (aucune activation My Semisto)"
  end

  test "registration is rejected without a valid token" do
    post "/api/v1/registrations",
         params: { participant_list_id: @list.id, registration: { email: "x@example.com" } }, as: :json
    assert_response :unauthorized
  end
end
