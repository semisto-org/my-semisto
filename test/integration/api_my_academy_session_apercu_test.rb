require "test_helper"

# v2 : l'onglet « Aperçu » d'une session Academy
# (`GET /api/v1/my/academy/sessions/:id/overview`), pour l'écran React
# `/app/academy/sessions/:id/overview`. Les lectures de l'écran v1
# `/participant_lists/:id/overview`, la même garde que l'onglet « Inscrit·es »
# (l'outil Formation : membre du projet, sans grant `academio`), et les
# écritures de la fiche par les portes existantes.
class ApiMyAcademySessionApercuTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    @lieu = @hub.training_locations.create!(name: "Les 4 Sources")
    @session = session!("Taille d'hiver")
    @liste = @session.training_root
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def session!(nom, hub: @hub, membre: @moi)
    projet = Project.create!(hub: hub, name: nom, kind: "academy", academy_status: "planned", registration_mode: "closed",
                             creator: @moi, access: "invite_only", max_participants: 12,
                             training_type: (hub == @hub ? @type : nil))
    projet.project_memberships.create!(user: membre)
    projet.install_tool!(kind: "participant_list", name: "Formation", creator: @moi) if projet.tools.find_by(kind: "participant_list").nil?
    projet
  end

  def calendrier = @calendrier ||= @session.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording

  def seance!(titre, debut, fin: nil, journee: false, **attrs)
    Recording.compose!(bucket: @session, creator: @moi, parent: calendrier,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin, all_day: journee, **attrs), title: titre)
  end

  def lire(id = @liste.id, headers: {})
    get "/api/v1/my/academy/sessions/#{id}/overview", headers: headers
    assert_response :success
    JSON.parse(response.body).fetch("academy_session_apercu")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "l'en-tête : l'onglet Aperçu est en v2, et actif ici" do
    a = lire
    assert_equal [ @liste.id, @session.id, false ], a.values_at("id", "projet_id", "lecture")
    assert_equal "Taille d'hiver", a.dig("entete", "session", "nom")
    apercu = a.dig("entete", "onglets").find { |o| o["cle"] == "overview" }
    assert_equal [ "Aperçu", "/app/academy/sessions/#{@liste.id}/overview" ], apercu.values_at("libelle", "url")
    assert_equal "/app/academy/sessions/#{@liste.id}/settings", a.dig("entete", "reglages")
    assert_equal "/app/academy/sessions/#{@liste.id}/emails", a.dig("emails_auto", "url"), "the e-mails tab is in v2"
  end

  test "les séances : annulées comprises, par date, lieu, rendez-vous, logistique, journée entière" do
    tard = seance!("Jour 2", 3.days.from_now.change(hour: 9), fin: 3.days.from_now.change(hour: 17), location: "Verger du haut")
    tot = seance!("Jour 1", 2.days.from_now.beginning_of_day, journee: true, meeting_point: "8h30 au parking")
    annulee = seance!("Jour 0", 1.day.from_now.change(hour: 9), meeting_point: "Gare")
    annulee.recordable.update_columns(cancelled_at: Time.current)

    s = lire["seances"]
    assert_equal [ annulee.id, tot.id, tard.id ], s.map { |x| x["id"] }
    assert_equal [ true, false ], [ s[0]["annulee"], s[0]["logistique"] ], "une séance annulée ne porte pas le badge Logistique (v1)"
    assert_equal [ "Jour 1", "8h30 au parking", true, true ], s[1].values_at("titre", "point_rdv", "logistique", "journee")
    assert_equal [ "Verger du haut", false, false ], s[2].values_at("lieu", "logistique", "journee")
    assert_equal "/app/academy/sessions/#{@liste.id}/classes/#{tard.id}", s[2]["url"]
    assert_equal tard.recordable.starts_at.iso8601, s[2]["debut"]
    assert_equal tard.recordable.ends_at.iso8601, s[2]["fin"]
    assert_nil s[1]["fin"]
    assert_equal "/app/academy/sessions/#{@liste.id}/classes/new", lire["ajouter_seance"]
  end

  test "sans Calendrier : pas de séance, ni « Ajouter une séance »" do
    a = lire
    assert_empty a["seances"]
    assert_nil a["ajouter_seance"]
  end

  test "la note et la fiche, avec les listes de choix de la v1" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    @session.update!(coordinator_note: "Prévoir les sécateurs", starts_on: Date.new(2027, 3, 15), ends_on: Date.new(2027, 3, 17),
                     training_location: @lieu, facilitator_ids: [ contact.id ], registration_mode: "open")
    a = lire
    assert_equal "Prévoir les sécateurs", a["note"]
    f = a["fiche"]
    assert_equal [ "Taille d'hiver", "2027-03-15", "2027-03-17", 12 ], f.values_at("nom", "du", "au", "places")
    assert_equal({ "id" => @type.id, "nom" => "Taille", "couleur" => "#EF4444" }, f["type"])
    assert_equal({ "id" => @lieu.id, "nom" => "Les 4 Sources" }, f["lieu"])
    assert_equal [ "open", "Ouverte" ], f.values_at("mode", "mode_libelle")
    assert_equal "planned", f["statut"]
    assert_equal [ { "id" => contact.id, "nom" => contact.display_name } ], f["formateurs"]
    fo = a["formulaire"]
    assert_includes fo["types"], { "id" => @type.id, "nom" => "Taille" }
    assert_includes fo["lieux"], { "id" => @lieu.id, "nom" => "Les 4 Sources" }
    assert_equal Project::ACADEMY_STATUSES, fo["statuts"].map { |x| x["cle"] }
    assert_equal Project::REGISTRATION_MODES, fo["modes"].map { |x| x["cle"] }
    assert_includes fo["formateurs_proposables"], { "id" => contact.id, "nom" => contact.display_name }
  end

  test "en lecture seule : ni listes de choix, ni « Ajouter une séance », ni Réglages ; une séance s'ouvre en v1" do
    s = seance!("Jour 1", 2.days.from_now.change(hour: 9))
    page = Api::V1::MyAcademySessionsController::Apercu.new(@liste, @session, Academio::SessionHeader.new(@liste), [ s ], calendrier, true)
    a = JSON.parse(AcademySessionApercuResource.new(page).serialize).fetch("academy_session_apercu")
    assert a["lecture"]
    assert_nil a["formulaire"]
    assert_nil a["ajouter_seance"]
    assert_nil a.dig("entete", "reglages")
    assert_equal "/app/events/#{s.id}", a.dig("seances", 0, "url")
  end

  test "la fiche s'écrit par les portes existantes : la note, le statut, puis le nom et les dates" do
    patch "/api/v1/projects/#{@session.id}/training", params: { coordinator_note: "Une ligne", academy_status: "confirmed" }, headers: ORIGINE, as: :json
    assert_response :success
    patch "/api/v1/projects/#{@session.id}", params: { name: "Taille de printemps", starts_on: "2027-04-01", ends_on: "2027-04-02" }, headers: ORIGINE, as: :json
    assert_response :success
    a = lire
    assert_equal "Une ligne", a["note"]
    assert_equal [ "Taille de printemps", "2027-04-01", "2027-04-02", "confirmed" ], a["fiche"].values_at("nom", "du", "au", "statut")
  end

  test "sans le grant academio : l'onglet s'ouvre (la garde est celle de l'outil Formation)" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    assert_equal "Taille d'hiver", lire.dig("fiche", "nom")
  end

  test "une session fermée dont je ne suis pas membre : 404, rien ne sort" do
    fermee = session!("Session secrète", membre: @autre)
    fermee.update!(coordinator_note: "Note secrète")
    memberships(:one_wallonie).update_column(:role, "member")
    get "/api/v1/my/academy/sessions/#{fermee.training_root.id}/overview"
    assert_response :not_found
    assert_not_includes response.body, "secrète"
  end

  test "isolation : la session d'un autre hub sort en 404" do
    Membership.find_or_create_by!(user: @moi, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    ailleurs = Current.set(user: @moi, hub: hubs(:catalunya)) { session!("Poda catalana", hub: hubs(:catalunya)) }
    get "/api/v1/my/academy/sessions/#{ailleurs.training_root.id}/overview"
    assert_response :not_found
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    get "/api/v1/my/academy/sessions/#{@liste.id}/overview", headers: auth_for(@moi, %w[academio])
    assert_response :forbidden
    assert_equal "Taille d'hiver", lire(headers: auth_for(@moi, %w[projecto])).dig("fiche", "nom")
  end
end
