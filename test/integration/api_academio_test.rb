require "test_helper"

# ISC-436 — Academio par l'API : activités, présences (upsert idempotent),
# packs d'inscription, référentiels — tout derrière le grant academio.
class ApiAcademioTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "academio") { |g| g.granted_by = @user }
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli", scopes: %w[projecto academio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @type = TrainingType.create!(hub: @hub, name: "Cursus")
    @location = TrainingLocation.create!(hub: @hub, name: "Les 4 Sources")
    @activity = Project.create!(hub: @hub, name: "CFC 2026", kind: "academy", creator: @user,
                                training_type: @type, training_location: @location)
    @activity.project_memberships.create!(user: @user)
    parent = Recording.compose!(bucket: @activity, creator: @user, recordable: ParticipantList.new, title: "Participants")
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Ana", last_name: "B", email: "ana@exemple.org")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: parent,
                                      recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"),
                                      title: "Ana").recordable
    schedule = Recording.compose!(bucket: @activity, creator: @user, recordable: Schedule.new, title: "Agenda")
    @session = Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                                  recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 12, 9)),
                                  title: "Séance 1").recordable
  end

  test "activités : la liste porte type, lieu et inscrits ; le détail ses séances" do
    get "/api/v1/academio/activities", headers: @auth
    assert_response :success
    activity = JSON.parse(response.body)["activities"].find { |a| a["name"] == "CFC 2026" }
    assert_equal "Cursus", activity["training_type"]
    assert_equal 1, activity["registered_count"]

    get "/api/v1/academio/activities/#{@activity.id}", headers: @auth
    sessions = JSON.parse(response.body).dig("activity", "sessions")
    assert_equal 1, sessions.size
    assert_equal "Séance 1", sessions.first["title"]
  end

  # #1017 (ISC-854) — le détail d'une activité porte SON BILAN, calculé par le
  # même rapport que les deux écrans. Sans cet objet, le CLI et les agents
  # devraient rejouer le calcul — c'est-à-dire en inventer une version de plus.
  test "activité : le détail porte le bilan, au centime près, du même rapport que les écrans" do
    categorie = Recording.compose!(bucket: @activity, creator: @user,
      recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 30_000),
      title: "Plein tarif").recordable
    @participant.update!(participant_category: categorie)
    @participant.payments.create!(amount_cents: 10_000, status: "paid", kind: "deposit")
    @participant.payments.create!(amount_cents: 5_000, status: "pending", kind: "balance")
    @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "200", vat_rate: "0",
                          payment_method: "bank_transfer", status: "received", project: @activity)
    @hub.expenses.create!(name: "Salle", amount_excl_vat_euros: "50", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", project: @activity)

    get "/api/v1/academio/activities/#{@activity.id}", headers: @auth
    assert_response :success
    finances = JSON.parse(response.body).dig("activity", "finances")

    rapport = Academio::ActivityFinancialReport.for(@activity)
    assert_equal rapport.to_h.transform_keys(&:to_s), finances,
      "l'API doit servir EXACTEMENT le rapport — pas un second calcul"
    assert_equal({ "inscriptions_cents" => 10_000, "pending_cents" => 5_000,
                   "other_revenue_cents" => 20_000, "expenses_cents" => 5_000,
                   "net_cents" => 25_000, "expected_cents" => 30_000, "inscriptions_excl_vat_cents" => 10_000,
                   "other_revenue_excl_vat_cents" => 20_000, "vat_rate" => 0.0,
                   "outstanding_cents" => 20_000, "discounts_cents" => 0,
                   # Hors règle de contribution (aucune règle posée) : pas de pot commun.
                   "contribution" => nil }, finances)
  end

  test "présences : upsert idempotent, bascule present, feuille par séance" do
    2.times do
      post "/api/v1/academio/attendances",
           params: { participant_id: @participant.id, schedule_entry_id: @session.id }, headers: @auth
      assert_response :created
    end
    assert_equal 1, Attendance.count

    post "/api/v1/academio/attendances",
         params: { participant_id: @participant.id, schedule_entry_id: @session.id, present: "false" }, headers: @auth
    assert_equal false, Attendance.sole.present

    get "/api/v1/academio/attendances?schedule_entry_id=#{@session.id}", headers: @auth
    assert_equal 1, JSON.parse(response.body)["attendances"].size
  end

  test "packs : ajout avec prix par défaut du pack, listing par participant" do
    pack = Recording.compose!(bucket: @activity, creator: @user,
                              recordable: TrainingPack.new(name: "Pack repas", price_cents: 12000), title: "Pack repas").recordable
    post "/api/v1/academio/registration_packs",
         params: { participant_id: @participant.id, training_pack_id: pack.id }, headers: @auth
    assert_response :created
    assert_equal 12000, JSON.parse(response.body).dig("registration_pack", "price_cents")

    get "/api/v1/academio/registration_packs?participant_id=#{@participant.id}", headers: @auth
    assert_equal 1, JSON.parse(response.body)["registration_packs"].size
  end

  test "référentiels : types et lieux du hub" do
    get "/api/v1/academio/types", headers: @auth
    assert(JSON.parse(response.body)["types"].any? { |t| t["name"] == "Cursus" })
    get "/api/v1/academio/locations", headers: @auth
    assert(JSON.parse(response.body)["locations"].any? { |l| l["name"] == "Les 4 Sources" })
  end

  test "sans grant academio : 403 même si le jeton PORTE le scope (ISC-372)" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    token = ApiToken.create!(user: autre, hub: @hub, name: "nu", scopes: %w[projecto academio])
    get "/api/v1/academio/activities", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end
end
