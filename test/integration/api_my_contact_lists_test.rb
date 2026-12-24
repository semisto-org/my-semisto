require "test_helper"

# The network lists of the CRM (Michael, 2026-12-24, lot 3): typed categories
# beside the free tags, the know-how of each member, their commune on a map
# (never their address), and « Ajouter à la demande », written on the
# requester's card and sent to nobody.
class ApiMyContactListsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin, @member = users(:one), users(:two) # one is admin of Wallonie, two a member
    [ @admin, @member ].each do |user|
      InterfaceGrant.find_or_create_by!(user: user, hub: @hub, interface: "contacto") { |g| g.granted_by = user }
    end
    @antoine = @hub.contacts.create!(kind: "person", first_name: "Antoine", last_name: "Exemple", city: "Gembloux", postal_code: "5030")
    @firm = @hub.contacts.create!(kind: "organisation", organisation_name: "Jardins Exemple", city: "Mons", postal_code: "7000")
    @julie = @hub.contacts.create!(kind: "person", first_name: "Julie", last_name: "Exemple")
    ContactLink.create!(person: @julie, organisation: @firm, role: "Gérante")
    @school = @hub.contacts.create!(kind: "organisation", organisation_name: "École Exemple", city: "Namur", postal_code: "5000")
    CommunePosition.create!(key: "gembloux", name: "Gembloux", latitude: 50.56, longitude: 4.69, geocoded_at: Time.current)
    CommunePosition.create!(key: "mons", name: "Mons", latitude: 50.45, longitude: 3.95, geocoded_at: Time.current)
    CommunePosition.create!(key: "namur", name: "Namur", latitude: 50.47, longitude: 4.87, geocoded_at: Time.current)
    @elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs")
    enter @admin
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def lists
    get "/api/v1/my/contact-lists"
    json["contact_lists"]
  end

  def contractors = @hub.contact_lists.find_by!(name: "Entrepreneurs de jardin")

  def add(contact, list = contractors, **params)
    post "/api/v1/my/contact-lists/#{list.id}/entries", params: { contact_id: contact.id }.merge(params), headers: ORIGIN, as: :json
  end

  test "a hub starts with the six lists of the mock-up, counted" do
    assert_equal [ "Entrepreneurs de jardin", "Propriétaires", "Porteurs de projet", "Pépinières", "Communes", "Relais" ], lists["lists"].pluck("name")
    add(@antoine, skills: [ "Plantation" ])
    assert_equal 1, lists["lists"].first["count"]
    assert_equal 6, @hub.contact_lists.count
  end

  test "a member shows their know-how, their commune and its province; a person without a city takes their organisation's" do
    lists
    add(@antoine, skills: [ "Plantation", "Taille" ], note: "Partenaire depuis 2023")
    assert_response :created
    add(@julie, skills: [ "Entretien" ])
    get "/api/v1/my/contact-lists/#{contractors.id}"
    rows = json.dig("contact_list", "rows")
    assert_equal [ "Antoine EXEMPLE", "Julie EXEMPLE" ], rows.map { _1.dig("contact", "name") }
    assert_equal [ [ "Plantation", "Taille" ], "Gembloux", "Namur", [ 50.56, 4.69 ] ], rows[0].values_at("skills", "city", "province", "point")
    assert_equal [ "Mons", "Hainaut", "Jardins Exemple" ], [ rows[1]["city"], rows[1]["province"], rows[1].dig("organisation", "name") ]
    assert_equal [ "Hainaut", "Namur" ], json.dig("contact_list", "provinces")
  end

  test "filters by know-how and province; a request puts the nearest first, with the distance" do
    lists
    add(@antoine, skills: [ "Plantation" ])
    add(@julie, skills: [ "Entretien" ])
    request = @hub.contact_requests.create!(contact: @school, title: "Forêt comestible dans la cour")
    get "/api/v1/my/contact-lists/#{contractors.id}", params: { skill: "Entretien" }
    assert_equal [ "Julie EXEMPLE" ], json.dig("contact_list", "rows").map { _1.dig("contact", "name") }
    get "/api/v1/my/contact-lists/#{contractors.id}", params: { province: "Namur" }
    assert_equal [ "Antoine EXEMPLE" ], json.dig("contact_list", "rows").map { _1.dig("contact", "name") }
    get "/api/v1/my/contact-lists/#{contractors.id}", params: { request_id: request.id }
    rows = json.dig("contact_list", "rows")
    assert_equal [ "Antoine EXEMPLE", "Julie EXEMPLE" ], rows.map { _1.dig("contact", "name") }
    assert_equal 16, rows[0]["km"]
    assert_equal "Forêt comestible dans la cour", json.dig("contact_list", "request", "title")
  end

  test "know-how outside the list, a contact twice or from another hub are refused" do
    lists
    add(@antoine, skills: [ "Cuisine" ])
    assert_response :unprocessable_content
    add(@antoine)
    add(@antoine)
    assert_equal "already_in_list", code
    add(@elsewhere)
    assert_equal "contact_missing", code
  end

  test "only hub admins shape the lists; know-how removed leaves the members" do
    lists
    add(@antoine, skills: [ "Plantation", "Mares" ])
    enter @member
    patch "/api/v1/my/contact-lists/#{contractors.id}", params: { name: "Paysagistes" }, headers: ORIGIN, as: :json
    assert_response :forbidden
    add(@julie)
    assert_response :created
    enter @admin
    patch "/api/v1/my/contact-lists/#{contractors.id}", params: { skills: [ "Plantation" ] }, headers: ORIGIN, as: :json
    assert_equal [ "Plantation" ], json.dig("contact_list", "skills")
    assert_equal [ "Plantation" ], contractors.entries.find_by(contact: @antoine).skills
    post "/api/v1/my/contact-lists", params: { name: "Graines", color: "green" }, headers: ORIGIN, as: :json
    assert_response :created
    delete "/api/v1/my/contact-lists/#{json.dig('contact_list', 'id')}", headers: ORIGIN, as: :json
    assert_response :no_content
  end

  test "taking someone out of a list keeps the contact" do
    lists
    add(@antoine)
    delete "/api/v1/my/contact-lists/#{contractors.id}/entries/#{json.dig('entry', 'id')}", headers: ORIGIN, as: :json
    assert_response :no_content
    assert Contact.exists?(@antoine.id)
  end

  test "« Ajouter à la demande » writes on the requester's card, and nothing is sent" do
    request = @hub.contact_requests.create!(contact: @school, title: "Forêt comestible dans la cour")
    assert_no_emails do
      post "/api/v1/my/contact-requests/#{request.id}/propose", params: { contact_id: @antoine.id }, headers: ORIGIN, as: :json
    end
    assert_response :created
    note = @school.interactions.sole
    assert_equal [ "note", request.id ], [ note.kind, note.contact_request_id ]
    assert_includes note.body.to_plain_text, "Antoine EXEMPLE"
  end

  test "merging two contacts keeps their lists, once" do
    lists
    twin = @hub.contacts.create!(kind: "person", first_name: "Antoine", last_name: "Exemple")
    add(@antoine)
    add(twin)
    add(twin, @hub.contact_lists.find_by!(name: "Relais"))
    @antoine.merge_into!(twin, actor: @admin)
    assert_equal 2, @antoine.contact_list_entries.count
  end

  test "the lens is needed" do
    InterfaceGrant.where(user: @admin, interface: "contacto").delete_all
    get "/api/v1/my/contact-lists"
    assert_response :forbidden
  end
end
