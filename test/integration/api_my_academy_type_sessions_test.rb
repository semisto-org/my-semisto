require "test_helper"

# v2 : la page d'une activité du catalogue (`GET /api/v1/my/academy/types/:id/sessions`),
# pour l'écran React `/app/academy/types/:id/sessions`. Les lectures de l'écran
# v1 `/academio/activities/:id` (`Academio::ActivitiesController#show`), la même
# garde (le grant `academio` dans le hub courant), et rien d'un autre hub.
class ApiMyAcademyTypeSessionsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444", description: "<p>Tailler <b>les</b> fruitiers</p>")
    @graft = @hub.training_types.create!(name: "Greffe", color: "#22C55E")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def session!(name, jours: [], statut: "planned", membre: true, type: @type, places: nil, journee: false)
    project = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: statut, registration_mode: "closed",
                             creator: @me, access: "invite_only", training_type: type, max_participants: places.to_i)
    project.project_memberships.create!(user: membre ? @me : @other_one)
    unless jours.empty?
      calendar = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
      jours.each_with_index do |day, i|
        entry = journee ? ScheduleEntry.new(starts_at: day.in_time_zone, all_day: true)
                         : ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: 9), ends_at: day.in_time_zone.change(hour: 17))
        Recording.compose!(bucket: project, creator: @me, parent: calendar, recordable: entry, title: "Jour #{i + 1}")
      end
    end
    project
  end

  def register!(project, status)
    list = project.tools.find_by(kind: "participant_list")&.root_recording ||
            project.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice#{SecureRandom.hex(3)}@exemple.org")
    Recording.compose!(bucket: project, creator: @me, parent: list,
                       recordable: Participant.new(contact: contact, status: status, source: "manual"), title: "Alice")
  end

  def read(type = @type)
    get "/api/v1/my/academy/types/#{type.id}/sessions"
    assert_response :success
    JSON.parse(response.body).fetch("academy_type_sessions")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "l'en-tête : couleur, nom, description sans balises, site, notes, workflow, liens, organiser" do
    @type.update!(website_url: "https://www.semisto.org/taille", notes: "<h1>Matériel</h1><p>Prévoir des <em>sécateurs</em></p>")
    @type.workflow_steps.create!(title: "Publier", phase: "publish", anchor: "published", offset_days: 0, at_time: "09:00")

    p = read
    t = p["type"]
    assert_equal [ @type.id, "Taille", "#EF4444" ], t.values_at("id", "nom", "couleur")
    assert_equal "Tailler les fruitiers", t["description"], "le HTML importé est retiré, comme en v1"
    assert_equal "https://www.semisto.org/taille", t["site_web"]
    assert_includes t["notes_html"], "<em>sécateurs</em>"
    assert_includes t["notes_html"], "<h3>Matériel</h3>", "les titres des notes passent sous ceux de la page"
    assert_equal 1, t["etapes"]
    assert_equal({ "catalogue" => "/app/academy/types", "fiche" => "/app/academy/types/#{@type.id}",
                   "workflow" => "/app/academy/types/#{@type.id}/workflow",
                   "modele_couts" => "/app/academy/types/#{@type.id}/costs",
                   "organize" => "/app/academy/sessions/new?type=#{@type.id}" }, p["liens"])
    assert_nil p.dig("modele_couts", "price_cents"), "sans modèle de coûts, pas de prix (v1)"
    assert_equal "/app/academy/types", p["sous_onglets"].find { |o| o["cle"] == "types" }["url"]
  end

  test "sans site ni notes : rien" do
    t = read["type"]
    assert_nil t["site_web"]
    assert_nil t["notes_html"]
  end

  # Le modèle refuse une adresse hors http(s) depuis peu ; une ligne plus
  # ancienne (reprise, saisie d'avant la règle) ne devient pas un lien.
  test "un site enregistré hors http(s) n'est pas servi comme lien" do
    TrainingType.where(id: @type.id).update_all([ "website_url = ?", "javascript:alert(1)" ])
    assert_nil read["type"]["site_web"]
  end

  test "le modèle de coûts renseigné : son prix TVAC, celui de la v1" do
    estimation = @type.save_cost_model!("participants" => 12, "margin_percent" => 30,
                                        "lines" => [ { "kind" => "trainer", "per" => "session", "quantity" => "2", "unit_euros" => "300" } ])
    assert_equal estimation.price_incl_vat_cents, read.dig("modele_couts", "price_cents")
    assert read.dig("modele_couts", "price_cents").positive?
  end

  test "ses sessions seulement : à venir par date, passées (faites ou annulées) à part, inscrits et places" do
    late = session!("Taille de printemps", jours: [ Date.current + 60 ], places: 12)
    early = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    done = session!("Taille d'automne", jours: [ Date.current - 40 ], statut: "done")
    cancelled = session!("Taille annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    session!("Greffe de mars", jours: [ Date.current + 3 ], type: @graft)
    without = session!("Sans séance")
    register!(late, "registered")
    register!(late, "confirmed")
    register!(late, "cancelled")

    p = read
    assert_equal [ early.id, late.id, without.id ], p["a_venir"].map { |s| s["id"] }, "triées par séance ; sans séance, en dernier (valeur nil)"
    assert_nil p["a_venir"].last["du"], "« date à fixer » : pas de date"
    assert_equal [ cancelled.id, done.id ].sort, p["passees"].map { |s| s["id"] }.sort
    spring = p["a_venir"].find { |s| s["id"] == late.id }
    assert_equal [ 2, 12 ], spring.values_at("inscrits", "capacity")
    assert_equal({ "id" => @type.id, "nom" => "Taille" }, spring["type"])
    assert p["passees"].find { |s| s["id"] == cancelled.id }["annulee"]
  end

  test "seulement les sessions que je peux ouvrir, comme la v1 (simple membre du hub)" do
    session!("Taille de l'équipe", jours: [ Date.current + 10 ], membre: false)
    memberships(:one_wallonie).update_column(:role, "member")
    p = read
    assert_empty p["a_venir"]
    assert_empty p["next_class_sessions"]
  end

  test "les prochaines séances : cinq au plus, par date, ni passées ni d'une session annulée, ni d'un autre type" do
    long = session!("Taille longue", jours: (1..6).map { |i| Date.current + (i * 7) })
    session!("Taille passée", jours: [ Date.current - 3 ], statut: "done")
    session!("Taille annulée", jours: [ Date.current + 1 ], statut: "cancelled")
    session!("Greffe", jours: [ Date.current + 2 ], type: @graft)
    day = session!("Taille d'un jour", jours: [ Date.current + 8 ], journee: true)

    class_sessions = read["next_class_sessions"]
    assert_equal 5, class_sessions.size
    assert_equal [ "Taille longue", "Taille d'un jour", "Taille longue", "Taille longue", "Taille longue" ], class_sessions.map { |s| s["session"] }
    first = class_sessions.first
    assert_equal "Jour 1", first["titre"]
    assert_equal false, first["journee"]
    assert_equal (Date.current + 7).in_time_zone.change(hour: 9).iso8601, first["debut"]
    assert_equal true, class_sessions.second["journee"]
    assert_equal AcademyActivitiesResource.session_link(long), first["url"]
    assert_equal AcademyActivitiesResource.session_link(day), class_sessions.second["url"]
  end

  test "sans le grant academio dans ce hub : 403" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/types/#{@type.id}/sessions"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "un jeton sans le scope academio : 403, même avec le grant ; avec lui, 200" do
    get "/api/v1/my/academy/types/#{@type.id}/sessions", headers: auth_for(@me, %w[projecto])
    assert_response :forbidden
    get "/api/v1/my/academy/types/#{@type.id}/sessions", headers: auth_for(@me, %w[projecto academio])
    assert_response :success
  end

  test "isolation : un type d'un autre hub n'existe pas (404)" do
    elsewhere = hubs(:catalunya).training_types.create!(name: "Taille ailleurs", color: "#3B82F6")
    get "/api/v1/my/academy/types/#{elsewhere.id}/sessions"
    assert_response :not_found
  end
end
