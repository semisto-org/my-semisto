require "test_helper"

# v2 : Semisto Experience dans l'Academy en React. Ce que lisent le calendrier
# (`GET /my/academy/experience`) et la page d'une date
# (`GET /my/academy/experience/:id`) ; même garde que l'écran v1 (le grant
# `academio` dans le hub courant), et rien d'un autre hub.
class ApiMyAcademyExperienceTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 7, 10)
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    @type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @venue = @hub.training_locations.create!(name: "Jardins d'ici")
    @mars = @hub.experience_slots.create!(training_type: @type, training_location: @venue, date: Date.new(2027, 3, 13),
                                          start_time: "09:30", end_time: "15:30", theme: "Greffe")
    @april = @hub.experience_slots.create!(training_type: @type, date: Date.new(2027, 4, 10), start_time: "10:00", end_time: "16:00")
    @nov = @hub.experience_slots.create!(training_type: @type, training_location: @venue, date: Date.new(2026, 11, 14),
                                         start_time: "09:30", end_time: "15:30", status: "closed")
    @agreement = @hub.experience_agreements.create!(body: "<p>Article 1</p>")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def propose(slot, title, first_name:, montrer_email: false)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}@exemple.org")
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    @hub.experience_proposals.create!(experience_slot: slot, experience_trainer: trainer, experience_agreement: @agreement,
                                      agreement_accepted_at: Time.current, title: title, summary: "Une journée au jardin.",
                                      program: "10h théorie, 11h pratique", max_participants: 14, billing_name: "#{first_name} Exemple",
                                      billing_number: "BE0000000000", show_email: montrer_email,
                                      planned_costs: [ { label: "Porte-greffes", amount_euros: "42,50" }, { label: "", amount_euros: "3" } ])
  end

  test "le calendrier : l'année d'office, les dates, leur état, les propositions à examiner, les volets" do
    propose(@mars, "Greffer ses fruitiers", first_name: "Julie")
    propose(@mars, "Tailler en hiver", first_name: "Hugo")
    get "/api/v1/my/academy/experience"
    assert_response :success
    e = JSON.parse(response.body)["academy_experience"]
    assert_equal 2026, e["year"], "l'année de la prochaine date ouverte"
    assert_equal [ 2026, 2027 ], e["years"]
    assert e["second_saturdays"]
    nov = e["dates"].sole
    assert_equal({ "date" => "2026-11-14", "state" => "closed", "state_label" => "Fermée", "location" => "Jardins d'ici", "limit_date" => nil },
                 nov.slice("date", "state", "state_label", "location", "limit_date"))
    assert_equal "/app/academy/experience/#{@nov.id}", nov["url"]
    assert_equal [ { "id" => @type.id, "name" => "Semisto Experience" } ], e["types"]
    assert_equal({ "date" => "2027-01-09", "start" => "09:30", "finish" => "15:30", "type_id" => @type.id, "venue_id" => @venue.id }, e["template"],
                 "le prochain deuxième samedi libre et encore ouvrable, les heures de la dernière date, le lieu d'office")
    assert_equal "/app/academy/experience", e["panes"].first["url"]
    assert_equal "/app/academy/experience/trainers", e["panes"].find { |v| v["key"] == "trainers" }["url"]
    assert_equal "/app/academy/experience/messages", e["panes"].find { |v| v["key"] == "conversations" }["url"]
    assert_equal "/app/academy/experience", e["subtabs"].find { |o| o["key"] == "experience" }["url"]

    get "/api/v1/my/academy/experience", params: { year: 2027 }
    e = JSON.parse(response.body)["academy_experience"]
    assert_equal [ "2027-03-13", "2027-04-10" ], e["dates"].map { |d| d["date"] }
    mars = e["dates"].first
    assert_equal({ "state" => "open", "theme" => "Greffe", "proposals" => 2, "limit_date" => "2026-12-13", "session" => nil },
                 mars.slice("state", "theme", "proposals", "limit_date", "session"))
    assert_nil e["dates"].last["theme"]
    assert_nil e["dates"].last["location"]
  end

  test "une année illisible vaut l'année d'office" do
    get "/api/v1/my/academy/experience", params: { year: "abc" }
    assert_equal 2026, JSON.parse(response.body).dig("academy_experience", "year")
  end

  test "la page d'une date : ses propositions, ce qu'on peut y faire, sa suppression impossible" do
    julie = propose(@mars, "Greffer ses fruitiers", first_name: "Julie")
    hugo = propose(@mars, "Tailler en hiver", first_name: "Hugo", montrer_email: true)
    get "/api/v1/my/academy/experience/#{@mars.id}"
    assert_response :success
    p = JSON.parse(response.body)["academy_experience_date"]
    assert_equal({ "date" => "2027-03-13", "state" => "open", "theme" => "Greffe", "venue_id" => @venue.id, "type_id" => @type.id,
                   "limit_date" => "2026-12-13", "status" => "open", "closable" => true },
                 p["date"].slice("date", "state", "theme", "venue_id", "type_id", "limit_date", "status", "closable"))
    assert_equal false, p["deletable"]
    assert_nil p["session"]
    a = p["proposals"].first
    assert_equal julie.id, a["id"]
    assert_equal "Julie EXEMPLE", a["trainer"]
    assert_equal({ "key" => "none", "label" => "Pas encore membre" }, a["membership"])
    assert_equal "À examiner", a["status_label"]
    assert_equal "email masqué", a["contact"], "l'email ne sort que si le formateur le montre"
    assert_equal "hugo@exemple.org", p["proposals"].last["contact"]
    assert_equal [ { "label" => "Porte-greffes", "amount_cents" => 4250 }, { "label" => "Frais", "amount_cents" => 300 } ], a["costs"]
    assert_equal 4550, a["fees_cents"]
    assert_equal 5000, a["price_cents"]
    assert_equal "Facture", a["remuneration"]
    assert_equal [ "10h théorie, 11h pratique" ], a["details"].map { |d| d["text"] }
    assert_match(/\AConvention v1 acceptée le /, a["agreement"])
    assert_equal [ true, true, true ], a.values_at("minimum_reglable", "retenable", "declinable")
    assert_equal "/app/academy/experience?year=2027", p.dig("links", "calendar")

    # Retenir passe par la route existante : la date est attribuée, la session créée.
    post "/api/v1/academio/experience_proposals/#{hugo.id}/select", headers: ORIGIN, as: :json
    assert_response :success
    get "/api/v1/my/academy/experience/#{@mars.id}"
    p = JSON.parse(response.body)["academy_experience_date"]
    assert_equal "assigned", p.dig("date", "state")
    assert_equal false, p.dig("date", "closable")
    assert_equal "Tailler en hiver", p.dig("session", "name")
    assert_match %r{\A/app/academy/sessions/\d+/overview\z}, p.dig("session", "url")
    assert_equal({ "proposal_id" => hugo.id, "cancellable" => true, "registrants" => 0, "minimum" => 6, "under_minimum" => true, "cancelled_on" => nil },
                 p["retained_session"].slice("proposal_id", "cancellable", "registrants", "minimum", "under_minimum", "cancelled_on"))
    assert_equal [ [ "declined", false, false ], [ "selected", false, false ] ],
                 p["proposals"].map { |x| [ x["status"], x["retenable"], x["declinable"] ] }
  end

  test "une date sans proposition se supprime" do
    get "/api/v1/my/academy/experience/#{@april.id}"
    assert JSON.parse(response.body).dig("academy_experience_date", "deletable")
  end

  test "sans le grant academio : 403 sur les deux lectures" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/experience"
    assert_response :forbidden
    get "/api/v1/my/academy/experience/#{@mars.id}"
    assert_response :forbidden
  end

  test "isolation : les dates d'un autre hub ne se lisent pas" do
    elsewhere = hubs(:catalunya)
    type = elsewhere.training_types.create!(name: "Experiència", experience: true)
    own = elsewhere.experience_slots.create!(training_type: type, date: Date.new(2026, 11, 14), start_time: "09:30", end_time: "15:30")
    get "/api/v1/my/academy/experience/#{own.id}"
    assert_response :not_found
    get "/api/v1/my/academy/experience", params: { year: 2026 }
    assert_equal [ @nov.id ], JSON.parse(response.body).dig("academy_experience", "dates").map { |d| d["id"] }
  end
end
