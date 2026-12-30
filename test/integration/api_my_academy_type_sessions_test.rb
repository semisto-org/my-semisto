require "test_helper"

# v2 : la page d'une activité du catalogue (`GET /api/v1/my/academy/types/:id/sessions`),
# pour l'écran React `/app/academy/types/:id/sessions`. Les lectures de l'écran
# v1 `/academio/activities/:id` (`Academio::ActivitiesController#show`), la même
# garde (le grant `academio` dans le hub courant), et rien d'un autre hub.
class ApiMyAcademyTypeSessionsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444", description: "<p>Tailler <b>les</b> fruitiers</p>")
    @greffe = @hub.training_types.create!(name: "Greffe", color: "#22C55E")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def session!(nom, jours: [], statut: "planned", membre: true, type: @type, places: nil, journee: false)
    projet = Project.create!(hub: @hub, name: nom, kind: "academy", academy_status: statut, registration_mode: "closed",
                             creator: @moi, access: "invite_only", training_type: type, max_participants: places.to_i)
    projet.project_memberships.create!(user: membre ? @moi : @autre)
    unless jours.empty?
      calendrier = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
      jours.each_with_index do |jour, i|
        entree = journee ? ScheduleEntry.new(starts_at: jour.in_time_zone, all_day: true)
                         : ScheduleEntry.new(starts_at: jour.in_time_zone.change(hour: 9), ends_at: jour.in_time_zone.change(hour: 17))
        Recording.compose!(bucket: projet, creator: @moi, parent: calendrier, recordable: entree, title: "Jour #{i + 1}")
      end
    end
    projet
  end

  def inscrire!(projet, statut)
    liste = projet.tools.find_by(kind: "participant_list")&.root_recording ||
            projet.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice#{SecureRandom.hex(3)}@exemple.org")
    Recording.compose!(bucket: projet, creator: @moi, parent: liste,
                       recordable: Participant.new(contact: contact, status: statut, source: "manual"), title: "Alice")
  end

  def lire(type = @type)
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

    p = lire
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
                   "organiser" => "/app/academy/sessions/new?type=#{@type.id}" }, p["liens"])
    assert_nil p.dig("modele_couts", "prix_cents"), "sans modèle de coûts, pas de prix (v1)"
    assert_equal "/app/academy/types", p["sous_onglets"].find { |o| o["cle"] == "types" }["url"]
  end

  test "sans site ni notes : rien" do
    t = lire["type"]
    assert_nil t["site_web"]
    assert_nil t["notes_html"]
  end

  # Le modèle refuse une adresse hors http(s) depuis peu ; une ligne plus
  # ancienne (reprise, saisie d'avant la règle) ne devient pas un lien.
  test "un site enregistré hors http(s) n'est pas servi comme lien" do
    TrainingType.where(id: @type.id).update_all([ "website_url = ?", "javascript:alert(1)" ])
    assert_nil lire["type"]["site_web"]
  end

  test "le modèle de coûts renseigné : son prix TVAC, celui de la v1" do
    estimation = @type.save_cost_model!("participants" => 12, "margin_percent" => 30,
                                        "lines" => [ { "kind" => "trainer", "per" => "session", "quantity" => "2", "unit_euros" => "300" } ])
    assert_equal estimation.price_incl_vat_cents, lire.dig("modele_couts", "prix_cents")
    assert lire.dig("modele_couts", "prix_cents").positive?
  end

  test "ses sessions seulement : à venir par date, passées (faites ou annulées) à part, inscrits et places" do
    tard = session!("Taille de printemps", jours: [ Date.current + 60 ], places: 12)
    tot = session!("Taille d'hiver", jours: [ Date.current + 10 ])
    faite = session!("Taille d'automne", jours: [ Date.current - 40 ], statut: "done")
    annulee = session!("Taille annulée", jours: [ Date.current + 5 ], statut: "cancelled")
    session!("Greffe de mars", jours: [ Date.current + 3 ], type: @greffe)
    sans = session!("Sans séance")
    inscrire!(tard, "registered")
    inscrire!(tard, "confirmed")
    inscrire!(tard, "cancelled")

    p = lire
    assert_equal [ tot.id, tard.id, sans.id ], p["a_venir"].map { |s| s["id"] }, "triées par séance ; sans séance, en dernier (valeur nil)"
    assert_nil p["a_venir"].last["du"], "« date à fixer » : pas de date"
    assert_equal [ annulee.id, faite.id ].sort, p["passees"].map { |s| s["id"] }.sort
    printemps = p["a_venir"].find { |s| s["id"] == tard.id }
    assert_equal [ 2, 12 ], printemps.values_at("inscrits", "capacite")
    assert_equal({ "id" => @type.id, "nom" => "Taille" }, printemps["type"])
    assert p["passees"].find { |s| s["id"] == annulee.id }["annulee"]
  end

  test "seulement les sessions que je peux ouvrir, comme la v1 (simple membre du hub)" do
    session!("Taille de l'équipe", jours: [ Date.current + 10 ], membre: false)
    memberships(:one_wallonie).update_column(:role, "member")
    p = lire
    assert_empty p["a_venir"]
    assert_empty p["prochaines_seances"]
  end

  test "les prochaines séances : cinq au plus, par date, ni passées ni d'une session annulée, ni d'un autre type" do
    longue = session!("Taille longue", jours: (1..6).map { |i| Date.current + (i * 7) })
    session!("Taille passée", jours: [ Date.current - 3 ], statut: "done")
    session!("Taille annulée", jours: [ Date.current + 1 ], statut: "cancelled")
    session!("Greffe", jours: [ Date.current + 2 ], type: @greffe)
    journee = session!("Taille d'un jour", jours: [ Date.current + 8 ], journee: true)

    seances = lire["prochaines_seances"]
    assert_equal 5, seances.size
    assert_equal [ "Taille longue", "Taille d'un jour", "Taille longue", "Taille longue", "Taille longue" ], seances.map { |s| s["session"] }
    premiere = seances.first
    assert_equal "Jour 1", premiere["titre"]
    assert_equal false, premiere["journee"]
    assert_equal (Date.current + 7).in_time_zone.change(hour: 9).iso8601, premiere["debut"]
    assert_equal true, seances.second["journee"]
    assert_equal AcademyActivitiesResource.lien_session(longue), premiere["url"]
    assert_equal AcademyActivitiesResource.lien_session(journee), seances.second["url"]
  end

  test "sans le grant academio dans ce hub : 403" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/types/#{@type.id}/sessions"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "un jeton sans le scope academio : 403, même avec le grant ; avec lui, 200" do
    get "/api/v1/my/academy/types/#{@type.id}/sessions", headers: auth_for(@moi, %w[projecto])
    assert_response :forbidden
    get "/api/v1/my/academy/types/#{@type.id}/sessions", headers: auth_for(@moi, %w[projecto academio])
    assert_response :success
  end

  test "isolation : un type d'un autre hub n'existe pas (404)" do
    ailleurs = hubs(:catalunya).training_types.create!(name: "Taille ailleurs", color: "#3B82F6")
    get "/api/v1/my/academy/types/#{ailleurs.id}/sessions"
    assert_response :not_found
  end
end
