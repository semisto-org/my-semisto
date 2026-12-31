require "test_helper"

# ISC-408/437 — pings (conversations idempotentes, archive irréversible) et
# échéanciers de paiement.
class ApiPingsPlansTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
  end

  test "ping : créer vers un ensemble exact, re-créer retombe sur la MÊME conversation" do
    post "/api/v1/pings", params: { user_ids: [ @other_one.id ], body: "Salut !" }, headers: @auth, as: :json
    assert_response :created
    id1 = JSON.parse(response.body).dig("ping", "id")

    post "/api/v1/pings", params: { user_ids: [ @other_one.id ], body: "Re !" }, headers: @auth, as: :json
    assert_equal id1, JSON.parse(response.body).dig("ping", "id"), "même ensemble de gens = même conversation"

    get "/api/v1/pings/#{id1}", headers: @auth
    assert_equal 2, JSON.parse(response.body)["messages"].size
  end

  test "répondre, puis archiver — et l'archive ne reçoit plus de réponse" do
    post "/api/v1/pings", params: { user_ids: [ @other_one.id ], body: "Début" }, headers: @auth, as: :json
    id = JSON.parse(response.body).dig("ping", "id")
    post "/api/v1/pings/#{id}/messages", params: { body: "Suite" }, headers: @auth, as: :json
    assert_response :created
    post "/api/v1/pings/#{id}/archive", headers: @auth
    assert JSON.parse(response.body).dig("ping", "archived")
    post "/api/v1/pings/#{id}/messages", params: { body: "Trop tard" }, headers: @auth, as: :json
    assert_response :not_found
  end

  test "on ne lit jamais la conversation des autres" do
    third_party = User.create!(email_address: "tiers@exemple.org", full_name: "Tiers", password: "secret-123")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @other_one, third_party ])
    conversation.ping_messages.create!(creator: @other_one, body: "privé")
    get "/api/v1/pings/#{conversation.id}", headers: @auth
    assert_response :not_found
  end

  test "plans : le plan et ses échéances, avec le découvert" do
    project = Project.create!(hub: @hub, name: "Formation", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    parent = Recording.compose!(bucket: project, creator: @user, recordable: ParticipantList.new, title: "P")
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Zoé", last_name: "P", email: "zoe@exemple.org")
    participant = Recording.compose!(bucket: project, creator: @user, parent: parent,
                                     recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"),
                                     title: "Zoé").recordable
    plan = PaymentPlan.create!(participant: participant)
    plan.payment_installments.create!(label: "Acompte", due_on: Date.new(2026, 9, 1), amount_cents: 10000)
    plan.payment_installments.create!(label: "Solde", due_on: Date.new(2026, 10, 1), amount_cents: 20000)

    get "/api/v1/payments/plans?participant_id=#{participant.id}", headers: @auth
    assert_response :success
    p = JSON.parse(response.body)["plans"].first
    assert_equal 30000, p["total_cents"]
    assert_equal 30000, p["outstanding_cents"]
    assert_equal %w[Acompte Solde], p["installments"].map { |i| i["label"] }
  end
end
