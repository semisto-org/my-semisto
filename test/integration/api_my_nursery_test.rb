require "test_helper"

# The « Pépinière » page of the member space (GET /my/nursery, POST
# /my/nursery/requests, PUT /nursery/plant_list). What this bench freezes:
# - only a member whose membership is PAID today reads it (an expired or unpaid
#   one is refused, although still a member), by team or portal session;
# - the latest list of the member's own hubs, never another hub's;
# - the directory card is linked only for a member still in the directory;
# - a request goes to the list's address and replies to the member; never by
#   token, never while impersonating;
# - publishing is for hub admins, and refuses a malformed list.
# Fictitious people.
class ApiMyNurseryTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  SECTIONS = [ { name: "Légumes vivaces", price_note: "3 €", plants: [
    { name: "Ail des ours", latin: "Allium ursinum", quantity: 50, status: "available" },
    { name: "Crosne", status: "growing", note: " " }
  ] } ].freeze

  setup do
    MySemisto::AuthThrottle.reset!
    MySemisto::CarpoolingParticipants::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "camille.portail@exemple.org", name: "Camille Portail", locale: "fr", portal_enabled: true)
    @enrollment = MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    @grower = Member.create!(email: "robin.serre@exemple.org", name: "Robin Serre", city: "Namur", visible_in_directory: true)
    @list = publish!
  end

  teardown do
    MySemisto::CarpoolingParticipants::Cadence.backend = nil
    MySemisto::AuthThrottle.reset!
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def publish!(hub: @hub, on: Date.new(2026, 4, 2), name: "Pépinière d'essai")
    Nursery::PlantList.create!(hub: hub, name: name, published_on: on, contact_email: "contact@exemple.org", contact_member: @grower, sections: SECTIONS)
  end

  def pay!(ends_on: Date.current.end_of_year, status: "paid")
    MembershipFee.create!(hub: @hub, member_enrollment: @enrollment, structure: @enrollment.structure, starts_on: ends_on.beginning_of_year,
                          ends_on: ends_on, amount_cents: 4200, status: status, source: "paid_manual")
  end

  def enter = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) })

  def nursery
    get "/api/v1/my/nursery"
    assert_response :success, response.body
    json["nursery"]
  end

  def ask(**body) = post("/api/v1/my/nursery/requests", params: body, as: :json, headers: ORIGIN)

  test "a paid member reads the list and the contact details, and the menu flag says so" do
    pay!
    enter
    n = nursery
    assert_equal "2026-04-02", n.dig("list", "published_on")
    section = n.dig("list", "sections", 0)
    assert_equal "3 €", section["price_note"]
    assert_equal({ "name" => "Ail des ours", "latin" => "Allium ursinum", "quantity" => 50, "status" => "available" }, section["plants"][0])
    assert_equal({ "name" => "Crosne", "status" => "growing" }, section["plants"][1])
    assert_equal "contact@exemple.org", n.dig("contact", "email")
    assert_equal({ "id" => @grower.id, "name" => "Robin Serre", "city" => "Namur", "avatar_url" => nil }, n.dig("contact", "member"))
    assert_equal @member.email, n["reply_to"]
    get "/api/v1/me"
    assert_equal true, json.dig("me", "membership_in_order")
  end

  test "an unpaid or expired membership is refused, although still a member" do
    pay!(status: "pending")
    pay!(ends_on: Date.current.prev_year.end_of_year)
    enter
    get "/api/v1/my/nursery"
    assert_response :forbidden
    assert_equal "not_in_good_standing", code
    assert_no_enqueued_emails { ask(message: "Bonjour") }
    assert_equal "not_in_good_standing", code
    get "/api/v1/me"
    assert_equal [ true, false ], json["me"].values_at("asbl_member", "membership_in_order")
  end

  test "the latest list of the member's hubs, never another hub's" do
    pay!
    publish!(on: Date.new(2026, 9, 1), name: "Automne")
    publish!(on: Date.new(2026, 1, 1), name: "Hiver")
    publish!(hub: hubs(:catalunya), on: Date.new(2026, 12, 1), name: "Ailleurs")
    enter
    assert_equal "Automne", nursery.dig("list", "name")
  end

  test "no list yet: an empty page, and no request" do
    pay!
    Nursery::PlantList.delete_all
    enter
    assert_equal [ nil, nil ], nursery.values_at("list", "contact")
    ask(message: "Bonjour")
    assert_response :unprocessable_content
    assert_equal "no_list", code
  end

  test "a contact who left the directory is not linked" do
    pay!
    @grower.update!(visible_in_directory: false)
    enter
    assert_nil nursery.dig("contact", "member")
  end

  test "a request writes to the nursery, which replies to the member" do
    pay!
    enter
    perform_enqueued_jobs { ask(message: "Je passe samedi.\n<b>Merci</b>", plants: [ "Ail des ours", "Ail des ours", " Crosne " ]) }
    assert_response :created, response.body
    assert json["notice"].present?
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "contact@exemple.org" ], mail.to
    assert_equal [ "camille.portail@exemple.org" ], mail.reply_to
    assert_equal "Demande de plants de Camille Portail", mail.subject
    assert_includes mail.text_part.decoded, "- Ail des ours"
    assert_includes mail.text_part.decoded, "Les 2 plants demandés"
    assert_includes mail.html_part.decoded, "&lt;b&gt;Merci"
    assert_includes mail.html_part.decoded, "2 avril 2026"
  end

  test "an empty or oversized request says which field is wrong" do
    pay!
    enter
    { { message: "  " } => %w[empty message],
      { message: "a" * 3001 } => %w[message_too_long message],
      { plants: Array.new(81) { "Plant #{_1}" } } => %w[too_many_plants plants] }.each do |body, expected|
      assert_no_enqueued_emails { ask(**body) }
      assert_response :unprocessable_content
      assert_equal expected, json["error"].values_at("code", "field")
      assert json.dig("error", "message").present?
    end
    ask(plants: "Ail")
    assert_equal "invalid", code
  end

  test "ten requests an hour, then a pause" do
    pay!
    enter
    10.times { ask(message: "Bonjour") }
    assert_response :created
    ask(message: "Bonjour")
    assert_response :too_many_requests
  end

  test "impersonating reads the page but never writes for the person" do
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@member) }
    assert_equal "Pépinière d'essai", nursery.dig("list", "name")
    assert_no_enqueued_emails { ask(message: "Bonjour") }
    assert_response :forbidden
    assert_equal "impersonation_refused", code
  end

  test "a hub admin publishes the whole list by token; a token never sends a request" do
    user = users(:one)
    auth = { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "Essai", scopes: [ "projecto" ]).raw_token}" }
    MemberEnrollment.find_or_create_by!(member: @grower, hub: @hub) { |e| e.structure = structures(:semisto_asbl) }
    body = { name: "Hiver", published_on: "2026-12-20", contact_email: " Contact@exemple.org ", contact_member_id: @grower.id, sections: SECTIONS }

    assert_difference -> { Nursery::PlantList.count }, 1 do
      put "/api/v1/nursery/plant_list", params: body, as: :json, headers: auth
    end
    assert_response :created, response.body
    assert_equal 2, json.dig("plant_list", "plants_count")
    assert_equal [ @hub, "contact@exemple.org", @grower ], Nursery::PlantList.last.then { [ _1.hub, _1.contact_email, _1.contact_member ] }

    [ { sections: [] }, { sections: "x" }, { sections: [ { name: "Vide", plants: [] } ] }, { published_on: "hier" }, { contact_email: "x" },
      { sections: [ { name: "A", plants: [ { name: "B", status: "sold" } ] } ] }, { contact_member_id: 0 } ].each do |wrong|
      assert_no_difference(-> { Nursery::PlantList.count }) { put "/api/v1/nursery/plant_list", params: body.merge(wrong), as: :json, headers: auth }
      assert_response :unprocessable_content, wrong.inspect
    end

    enrollment = MemberEnrollment.find_or_create_by!(member: user.member, hub: @hub) { |e| e.structure = structures(:semisto_asbl) }
    MembershipFee.create!(hub: @hub, member_enrollment: enrollment, structure: enrollment.structure, starts_on: Date.current.beginning_of_year,
                          ends_on: Date.current.end_of_year, amount_cents: 4200, status: "paid", source: "paid_manual")
    post "/api/v1/my/nursery/requests", params: { message: "Bonjour" }, as: :json, headers: auth
    assert_response :forbidden
    assert_equal "screen_only", code
  end

  test "publishing is refused to a plain member and to the portal session" do
    pay!
    enter
    put "/api/v1/nursery/plant_list", params: { name: "X" }, as: :json, headers: ORIGIN
    assert_response :forbidden
    assert_equal "member_session_only", code

    user = users(:one)
    Membership.find_by(user: user, hub: @hub).update_columns(role: "member")
    token = ApiToken.create!(user: user, hub: @hub, name: "Essai", scopes: [ "projecto" ])
    put "/api/v1/nursery/plant_list", params: { name: "X" }, as: :json, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end
end
