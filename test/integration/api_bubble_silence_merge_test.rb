require "test_helper"

# Solde ISC-408 (silence par l'API) et la fusion de contacts
# d'ISC-441/#549 : trois gestes qui n'avaient pas de chemin hors écran.
class ApiBubbleSilenceMergeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "t", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "Cercle gestes", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                  recordable: Message.new, title: "À remonter")
  end

  # Les bubble-ups ont disparu avec la fonction « Remonter » (2026-11-16) :
  # leurs routes ne répondent plus.
  test "bubble up routes are gone" do
    post "/api/v1/recordings/#{@message.id}/bubble_up", headers: @auth, params: { when: "now" }
    assert_response :not_found
    get "/api/v1/my/bubble_ups", headers: @auth
    assert_response :not_found
  end

  # ── Silence global ─────────────────────────────────────────────────────────

  test "silence on, visible in the payload, then off" do
    assert_not @user.notifications_silenced?

    post "/api/v1/notifications/silence", headers: @auth
    assert_response :success
    assert JSON.parse(response.body)["silenced"]
    assert @user.reload.notifications_silenced?

    delete "/api/v1/notifications/silence", headers: @auth
    assert_response :success
    assert_not JSON.parse(response.body)["silenced"]
    assert_not @user.reload.notifications_silenced?
  end

  # ── Fusion de contacts ─────────────────────────────────────────────────────

  test "merging two contacts keeps the winner and 404s the loser" do
    winner = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Dupont")
    losing = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Dupond")

    post "/api/v1/recordings/#{winner.recording.id}/merge", headers: @auth,
         params: { merged_recording_id: losing.recording.id }
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal winner.recording.id, body.dig("recording", "id")

    assert Contact.exists?(winner.id)
    assert_not Contact.exists?(losing.id)
  end

  test "merge refuses non-contacts, cross-kind, and self" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Seule", last_name: "Fiche")
    organization = @hub.contacts.create!(kind: "organisation", organisation_name: "Semisto ASBL")

    post "/api/v1/recordings/#{@message.id}/merge", headers: @auth,
         params: { merged_recording_id: contact.recording.id }
    assert_response :unprocessable_content
    assert_equal "not_a_contact", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings/#{contact.recording.id}/merge", headers: @auth,
         params: { merged_recording_id: organization.recording.id }
    assert_response :unprocessable_content
    assert_equal "merge_refused", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings/#{contact.recording.id}/merge", headers: @auth,
         params: { merged_recording_id: contact.recording.id }
    assert_response :unprocessable_content
  end
end
