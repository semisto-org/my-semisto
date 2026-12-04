require "test_helper"

# v2, « Mon herbier » (GET /api/v1/my/herbarium), jumeau de l'écran My Semisto
# `MySemisto::HerbariumController#show` (dont `MySemistoHerbariumTest` garde la
# vue). Ce que ce banc gèle :
# - un tampon par activité vécue (inscription réelle) ou mission engagée, rangé
#   par année du plus récent au plus ancien, avec ses compteurs ;
# - les rendez-vous à venir restent « à cueillir », du plus proche au plus
#   lointain, leur année dite seulement si ce n'est pas l'année en cours ;
# - une liste d'attente ou une activité annulée ne laisse rien ;
# - l'herbier vide ; réservé aux membres de l'association ; sans fiche 404 ;
#   sans session 401 ; un jeton sans projecto 403.
# Personnes fictives.
class ApiMyHerbariumTest < ActionDispatch::IntegrationTest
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
    get "/api/v1/my/herbarium"
    assert_response :success
    body["herbarium"]
  end

  def contact
    @contact ||= Contact.find_or_create_by!(hub: @hub, member: @member) do |c|
      c.kind = "person"
      c.first_name = "Camille"
      c.last_name = "Essai"
      c.email = @member.email
    end
  end

  def activity(name, day, status: "registered", academy_status: "done")
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: academy_status, starts_on: day, ends_on: day)
    list = project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: list, recordable: Participant.new(contact: contact, status: status), title: "Camille")
    project
  end

  def mission(title, starts_on:)
    m = Mission.create!(hub: @hub, title: title, status: "open", duration_kind: "one_off", location_kind: "on_site", places: 5, first_step: "Venir", starts_on: starts_on)
    a = MissionAssignment.new(mission: m, member: @member, status: "active", engagement_accepted_at: Time.current - 30.days)
    a.save!(validate: false)
    m
  end

  test "un tampon par activité vécue, rangé par année ; ce qui vient reste à cueillir ; les compteurs" do
    greffe = activity("Greffer ses fruitiers", Date.new(2025, 3, 15))
    taille = activity("Taille des petits fruits", Date.new(2026, 10, 25))
    welcome = activity("Welcome Day", Date.new(2026, 11, 8), academy_status: "confirmed")
    rhisnes = mission("Chantier de plantation à Rhisnes", starts_on: Date.new(2026, 10, 15))
    plus_tard = activity("Récolte des noix", Date.new(2027, 1, 20), academy_status: "confirmed")
    activity("Liste d'attente", Date.new(2026, 9, 1), status: "waitlist")

    h = lire
    assert_not h["vide"]
    assert_equal({ "cueillis" => 3, "depuis" => 2025, "a_cueillir" => 2 }, h["compteurs"])
    assert_equal [ 2026, 2025 ], h["annees"].map { _1["annee"] }
    annee = h["annees"].first["tampons"]
    assert_equal [ "Taille des petits fruits", "Chantier de plantation à Rhisnes" ], annee.map { _1["titre"] }
    assert_equal "/app/member/activities/#{taille.id}", annee.first["lien"]
    assert_equal "academy", annee.first["pole"]
    assert_equal "25 octobre", annee.first["date"]
    assert_equal({ "pole" => "heroes", "lien" => "/my/missions/#{rhisnes.id}" }, annee.last.slice("pole", "lien"))
    assert_equal "/app/member/activities/#{greffe.id}", h["annees"].last["tampons"].sole["lien"]

    a_cueillir = h["a_cueillir"]
    assert_equal [ "Welcome Day", "Récolte des noix" ], a_cueillir.map { _1["titre"] }
    assert a_cueillir.all? { _1["a_cueillir"] }
    assert_equal "à cueillir le 8 novembre", a_cueillir.first["date"]
    assert_equal "à cueillir le 20 janvier 2027", a_cueillir.last["date"], "l'année se dit quand ce n'est pas celle-ci"
    assert_equal "/app/member/activities/#{welcome.id}", a_cueillir.first["lien"]
    assert_equal "/app/member/activities/#{plus_tard.id}", a_cueillir.last["lien"]
    assert_includes MySemisto::Herbarium::PLANTS, annee.first["plante"]
    assert_includes (-5..5), annee.first["inclinaison"]
  end

  test "l'herbier vide, et ce qu'il propose" do
    h = lire
    assert h["vide"]
    assert_equal({ "cueillis" => 0, "depuis" => nil, "a_cueillir" => 0 }, h["compteurs"])
    assert_equal [], h["annees"]
    assert_equal [], h["a_cueillir"]
    assert_equal true, h["activites"]
  end

  test "réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ; un jeton sans projecto 403" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/herbarium"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    sans = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: sans, role: "member")
    sans.update_columns(member_id: nil)
    sign_in_as sans
    get "/api/v1/my/herbarium"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/herbarium"
    assert_response :unauthorized

    jeton = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/herbarium", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end
end
