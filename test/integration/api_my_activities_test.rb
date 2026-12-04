require "test_helper"

# v2, « Mes activités » (GET /api/v1/my/activities), jumeau de l'écran My
# Semisto `MySemisto::AcademyController#index` (dont `MySemistoAcademyTest`
# garde la vue). Ce que ce banc gèle :
# - les activités accessibles, tous hubs, rangées En cours / À venir / Passées
#   (une activité annulée ou terminée retombe dans « Passées ») ;
# - la carte : type, statut, dates, compteurs de sessions et de documents ;
# - une activité d'un autre membre n'apparaît jamais ;
# - le formateur sans inscription est envoyé sur l'Espace formateur ;
# - réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ;
#   un jeton sans projecto 403.
# Personnes fictives.
class ApiMyActivitiesTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 11, 4, 9, 0)
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    sign_in_as @user
  end

  teardown { travel_back }

  def body = JSON.parse(response.body)

  def lire
    get "/api/v1/my/activities"
    assert_response :success
    body["member_activities"]
  end

  def create_activity(name, first, last, academy_status: "confirmed", hub: @hub)
    Project.create!(hub: hub, name: name, kind: "academy", creator: @user, academy_status: academy_status, starts_on: first, ends_on: last)
  end

  def enroll(activity, member: @member)
    list = activity.participant_list_root(creator: @user)
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"
      c.first_name = "Camille"
      c.last_name = "Essai"
      c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list, recordable: Participant.new(contact: contact, status: "registered"), title: "Camille")
    activity
  end

  def add_session(activity, title, starts_at)
    schedule = (activity.tools.find_by(kind: "schedule") || activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule, recordable: ScheduleEntry.new(starts_at: starts_at), title: title)
  end

  test "les activités rangées En cours, À venir, Passées, et leurs cartes" do
    en_cours = enroll(create_activity("Taille des petits fruits", Date.new(2026, 11, 3), Date.new(2026, 11, 5)))
    add_session(en_cours, "Jour 1", Time.zone.local(2026, 11, 3, 9))
    add_session(en_cours, "Jour 2", Time.zone.local(2026, 11, 4, 9))
    enroll(create_activity("Récolte des noix", Date.new(2027, 1, 20), Date.new(2027, 1, 20)))
    enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    enroll(create_activity("Greffer ses fruitiers", Date.new(2025, 3, 15), Date.new(2025, 3, 15), academy_status: "done"))
    enroll(create_activity("Annulée", Date.new(2026, 12, 1), Date.new(2026, 12, 1), academy_status: "cancelled"))
    create_activity("Pas pour moi", Date.new(2026, 11, 10), Date.new(2026, 11, 10))

    a = lire
    assert_nil a["trainer_space"]
    assert_match %r{\Ahttps://wa\.me/}, a["whatsapp_url"]
    assert_equal %w[ongoing upcoming past], a["sections"].map { _1["key"] }
    assert_equal [ "En cours", "À venir", "Passées" ], a["sections"].map { _1["label"] }
    ongoing, upcoming, past = a["sections"].map { |s| s["activities"].map { _1["name"] } }
    assert_equal [ "Taille des petits fruits" ], ongoing
    assert_equal [ "Welcome Day", "Récolte des noix" ], upcoming, "la plus proche d'abord"
    assert_equal [ "Annulée", "Greffer ses fruitiers" ], past, "la plus récente d'abord"
    assert_not_includes a.to_json, "Pas pour moi"

    carte = a["sections"].first["activities"].sole
    assert_equal en_cours.id, carte["id"]
    assert_equal "confirmed", carte.dig("status", "key")
    assert_equal I18n.t("academio.status.confirmed"), carte.dig("status", "label")
    assert_equal "2 sessions", carte["sessions"]
    assert_nil carte["documents"]
    assert_equal false, carte["album"]
    assert_equal "/my/academy/#{en_cours.id}", carte["href"]
    assert_match(/\A3 nov\.\s–\s4 nov\.\s2026\z/, carte["dates"], "les bornes des sessions, comme la v1")
    assert_equal "cancelled", a["sections"].last["activities"].first.dig("status", "key")
  end

  test "une inscription dans un autre hub se lit aussi" do
    enroll(create_activity("Stage en Catalogne", Date.new(2026, 11, 20), Date.new(2026, 11, 21), hub: hubs(:catalunya)))
    assert_equal [ "Stage en Catalogne" ], lire["sections"].sole["activities"].map { _1["name"] }
  end

  test "aucune activité : aucune section" do
    a = lire
    assert_nil a["trainer_space"]
    assert_equal [], a["sections"]
  end

  test "le formateur sans inscription est envoyé sur l'Espace formateur, avec une inscription il reste ici" do
    menee = create_activity("Module greffe", Date.new(2026, 11, 20), Date.new(2026, 11, 20))
    menee.update!(facilitator_ids: [ Contact.pour_utilisateur!(@hub, @user).id ])
    a = lire
    assert_equal "/my/trainer", a["trainer_space"]
    assert_equal [], a["sections"]

    enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    a = lire
    assert_nil a["trainer_space"]
    assert_equal [ "Welcome Day", "Module greffe" ], a["sections"].sole["activities"].map { _1["name"] }
  end

  test "réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ; un jeton sans projecto 403" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/activities"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    sans = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: sans, role: "member")
    sans.update_columns(member_id: nil)
    sign_in_as sans
    get "/api/v1/my/activities"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/activities"
    assert_response :unauthorized

    jeton = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/activities", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end
end
