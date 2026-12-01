require "test_helper"

class ApiStripeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Formation taille", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    cat = Recording.compose!(bucket: @project, creator: @user, parent: list,
                             recordable: ParticipantCategory.new(label: "Standard", price_cents: 12000), title: "Standard")
    contact = @hub.contacts.create!(kind: "person", first_name: "Ana", email: "ana@example.com")
    @participant_rec = Recording.compose!(bucket: @project, creator: @user, parent: list,
                                          recordable: Participant.new(contact: contact, participant_category: cat.recordable, status: "registered"), title: "Ana")
    @token = ApiToken.create!(user: @user, hub: @hub, name: "Site")
    @headers = { "Authorization" => "Bearer #{@token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
  end

  test "checkout-prep returns the outstanding amount for a participant" do
    post "/api/v1/checkouts", params: { participant_recording_id: @participant_rec.id }, headers: @headers, as: :json
    assert_response :ok
    body = JSON.parse(response.body)
    assert_equal 12000, body["amount_cents"]
    assert_equal @participant_rec.recordable_id, body.dig("metadata", "participant_id")
  end

  test "stripe webhook creates a paid Payment, idempotently" do
    event = {
      type: "checkout.session.completed",
      data: { object: { id: "cs_test_123", amount_total: 12000, metadata: { participant_id: @participant_rec.recordable_id, kind: "full" } } }
    }.to_json

    assert_difference -> { Payment.count }, 1 do
      post "/api/v1/stripe/webhook", params: event, headers: { "CONTENT_TYPE" => "application/json" }
    end
    assert_response :ok

    # same event again → no duplicate
    assert_no_difference -> { Payment.count } do
      post "/api/v1/stripe/webhook", params: event, headers: { "CONTENT_TYPE" => "application/json" }
    end
    assert_equal "paid", Payment.find_by(reference: "cs_test_123").status
  end
end
