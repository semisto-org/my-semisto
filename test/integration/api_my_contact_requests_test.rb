require "test_helper"

# The requests of the CRM (Michael, 2026-12-24, lot 2): from the first contact
# to the offer won or lost, and « À relancer » after 14 days without news, told
# to the owner only (nothing ever goes to the client).
class ApiMyContactRequestsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me, @colleague = users(:one), users(:two)
    [ @me, @colleague ].each do |user|
      InterfaceGrant.find_or_create_by!(user: user, hub: @hub, interface: "contacto") { |g| g.granted_by = user }
      member = user.member || user.create_member!(first_name: user.first_name, last_name: user.last_name, email: user.email_address)
      user.update!(member: member)
      MemberEnrollment.find_or_create_by!(member: member, hub: @hub)
    end
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0)
    @design = @hub.poles.create!(label: "Design Lab", canonical_key: "design_lab", position: 1)
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    @school = @hub.contacts.create!(kind: "organisation", organisation_name: "École des Tilleuls")
    ContactLink.create!(person: @lea, organisation: @school, role: "Directrice")
    @elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs", email: "bruno@exemple.org")
    enter @me
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def open_request(**params)
    post "/api/v1/my/contact-requests", params: { contact_id: @lea.id, title: "Formation pour l'équipe", origin: "phone", pole_id: @academy.id }.merge(params), headers: ORIGIN, as: :json
    json["contact_request"]
  end

  test "a new request belongs to whoever opened it, with the person's organisation and role" do
    r = open_request(amount_cents: 120_000)
    assert_response :created
    assert_equal [ "new", "phone", @me.id, "academy" ], [ r["status"], r["origin"], r.dig("owner", "id"), r.dig("pole", "key") ]
    assert_equal [ "École des Tilleuls", "Directrice" ], [ r.dig("organisation", "name"), r.dig("organisation", "role") ]
    assert_equal 120_000, r["amount_cents"]
  end

  test "the Design Labs pole is not offered: its requests stay in Terranova" do
    get "/api/v1/my/contact-requests"
    assert_equal [ "academy" ], json.dig("contact_requests", "options", "poles").pluck("key")
    open_request(pole_id: @design.id)
    assert_response :not_found
  end

  test "a contact of another hub, an owner without the lens, a made-up status are refused" do
    open_request(contact_id: @elsewhere.id)
    assert_equal "contact_missing", code
    outsider = User.create!(first_name: "Sans", last_name: "Lentille", email_address: "sans.lentille@exemple.org", password: "secret-secret-1")
    open_request(owner_id: outsider.id)
    assert_response :not_found
    open_request(status: "maybe")
    assert_response :unprocessable_content
  end

  test "the list counts each view and filters by pole, owner and origin" do
    open_request
    open_request(title: "Plants pour la cour", owner_id: "", origin: "website", pole_id: "")
    won = open_request(title: "Stage d'été")
    patch "/api/v1/my/contact-requests/#{won['id']}", params: { status: "won" }, headers: ORIGIN, as: :json
    get "/api/v1/my/contact-requests"
    list = json["contact_requests"]
    assert_equal({ "open" => 2, "won" => 1, "closed" => 0, "all" => 3 }, list["counts"])
    assert_equal [ "Plants pour la cour", "Formation pour l'équipe" ], list["rows"].pluck("title")
    get "/api/v1/my/contact-requests", params: { owner_id: "none" }
    assert_equal [ "Plants pour la cour" ], json.dig("contact_requests", "rows").pluck("title")
    get "/api/v1/my/contact-requests", params: { origin: "phone", view: "all" }
    assert_equal 2, json.dig("contact_requests", "rows").size
    get "/api/v1/my/contact-requests", params: { pole_id: @academy.id, view: "won" }
    assert_equal [ "Stage d'été" ], json.dig("contact_requests", "rows").pluck("title")
  end

  test "lost needs a reason; closing dates the request, reopening clears it" do
    r = open_request
    patch "/api/v1/my/contact-requests/#{r['id']}", params: { status: "lost" }, headers: ORIGIN, as: :json
    assert_equal "loss_reason_missing", code
    patch "/api/v1/my/contact-requests/#{r['id']}", params: { status: "lost", loss_reason: "Budget" }, headers: ORIGIN, as: :json
    assert_equal [ "lost", "Budget" ], json["contact_request"].values_at("status", "loss_reason")
    assert json.dig("contact_request", "closed_at")
    patch "/api/v1/my/contact-requests/#{r['id']}", params: { status: "first_contact" }, headers: ORIGIN, as: :json
    assert_nil json.dig("contact_request", "closed_at")
    assert_nil json.dig("contact_request", "loss_reason")
  end

  test "« Ça m'intéresse » toggles, « Je m'en charge » takes it" do
    r = open_request(owner_id: "")
    enter @colleague
    post "/api/v1/my/contact-requests/#{r['id']}/interest", headers: ORIGIN, as: :json
    assert_equal [ true, [ @colleague.id ] ], [ json.dig("contact_request", "interested_by_me"), json.dig("contact_request", "interested").pluck("id") ]
    post "/api/v1/my/contact-requests/#{r['id']}/interest", headers: ORIGIN, as: :json
    assert_equal [], json.dig("contact_request", "interested")
    post "/api/v1/my/contact-requests/#{r['id']}/take", headers: ORIGIN, as: :json
    assert_equal @colleague.id, json.dig("contact_request", "owner", "id")
  end

  test "an offer without news for 14 days is to follow up; its owner is told once, and nothing goes to the client" do
    r = open_request
    travel_to 10.days.ago do
      patch "/api/v1/my/contact-requests/#{r['id']}", params: { status: "offer_sent" }, headers: ORIGIN, as: :json
    end
    get "/api/v1/my/contact-requests/follow-ups"
    assert_equal 0, json.dig("contact_follow_ups", "all")

    travel_to 5.days.from_now do
      get "/api/v1/my/contact-requests/follow-ups", params: { mine: "1" }
      follow_ups = json["contact_follow_ups"]
      assert_equal [ 1, 1 ], follow_ups.values_at("mine", "all")
      assert_equal 15, follow_ups.dig("rows", 0, "days_without_news")

      assert_no_emails do
        assert_difference -> { Notification.where(recipient: @me, kind: "follow_up").count }, 1 do
          ContactRequestFollowUpJob.perform_now
          ContactRequestFollowUpJob.perform_now
        end
      end
    end
  end

  test "noting the follow-up writes on the person's card and starts the 14 days again; postponing brings it back on that day" do
    r = open_request
    travel_to 20.days.ago do
      patch "/api/v1/my/contact-requests/#{r['id']}", params: { status: "offer_sent" }, headers: ORIGIN, as: :json
    end
    assert ContactRequest.find(r["id"]).follow_up_due?
    post "/api/v1/my/contact-requests/#{r['id']}/follow-up", params: { body: "<p>Rappelée, elle attend le conseil d'école</p>" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal false, json.dig("contact_request", "follow_up_due")
    interaction = @lea.interactions.sole
    assert_equal [ "call", r["id"] ], [ interaction.kind, interaction.contact_request_id ]
    assert_equal "Rappelée, elle attend le conseil d'école", json.dig("contact_request", "exchanges", 0, "text")

    post "/api/v1/my/contact-requests/#{r['id']}/postpone", params: { days: 7 }, headers: ORIGIN, as: :json
    assert_equal (Date.current + 7).iso8601, json.dig("contact_request", "follow_up_on")
    travel_to 7.days.from_now do
      assert ContactRequest.find(r["id"]).follow_up_due?
    end
    post "/api/v1/my/contact-requests/#{r['id']}/postpone", params: { days: 0 }, headers: ORIGIN, as: :json
    assert_equal "invalid_days", code
  end

  test "the request shows in the person's feed" do
    open_request
    get "/api/v1/my/contacts/#{@lea.id}/relationship"
    item = json.dig("contact_relationship", "feed").find { |i| i["type"] == "request" }
    assert_equal [ "Formation pour l'équipe", "Nouvelle" ], item.values_at("title", "status_label")
  end

  test "another hub's requests are out of reach, and the lens is needed" do
    other = hubs(:catalunya).contact_requests.create!(contact: @elsewhere, title: "Ailleurs")
    get "/api/v1/my/contact-requests/#{other.id}"
    assert_response :not_found
    InterfaceGrant.where(user: @me, interface: "contacto").delete_all
    get "/api/v1/my/contact-requests"
    assert_response :forbidden
  end

  test "merging two contacts keeps the requests" do
    r = open_request
    twin = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea.bis@exemple.org")
    ContactRequest.find(r["id"]).update!(contact: twin)
    @lea.merge_into!(twin, actor: @me)
    assert_equal @lea.id, ContactRequest.find(r["id"]).contact_id
  end
end
