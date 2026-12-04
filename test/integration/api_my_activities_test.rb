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
    assert_equal "/app/member/activities/#{en_cours.id}", carte["href"]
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

  # ── La fiche (GET /api/v1/my/activities/:id), jumelle de `academy#show` ──

  def fiche(activity)
    get "/api/v1/my/activities/#{activity.id}"
    assert_response :success
    body["member_activity"]
  end

  def add_document(activity, name, entry: nil)
    doc = TrainingDocument.new(name: name, uploaded_by: "team", uploaded_at: Time.current, schedule_entry: entry)
    doc.file.attach(fixture_file_upload("sample.txt", "text/plain"))
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: name)
    doc
  end

  test "la fiche : en-tête et progression, session vedette, infos pratiques, frise, documents, inscription" do
    a = enroll(create_activity("Taille des petits fruits", Date.new(2026, 11, 1), Date.new(2026, 11, 20)))
    a.update!(photo_album_url: "https://photos.exemple.org/album")
    passee = add_session(a, "Les outils", Time.zone.local(2026, 11, 1, 9))
    vedette = add_session(a, "Tailler les groseilliers", Time.zone.local(2026, 11, 6, 10))
    vedette.recordable.update!(meeting_point: "Parking de la gare", meals_info: "Repas bio partagé", packing_list: "Bottes\nGants", notes: "<p>On taille <strong>ensemble</strong>.</p>")
    add_session(a, "Récolter", Time.zone.local(2026, 11, 20, 10))
    add_document(a, "Programme")
    add_document(a, "Fiche taille", entry: vedette.recordable)

    f = fiche(a)
    assert_nil f["trainer_space"]
    assert_equal "Taille des petits fruits", f["name"]
    assert_equal "Semisto Academy", f["eyebrow"]
    assert_equal "https://photos.exemple.org/album", f["album_url"]
    assert_equal({ "label" => "1 / 3 sessions passées", "percent" => 33 }, f["progress"])

    v = f["featured"]
    assert_equal "upcoming", v["state"]
    assert_equal "Prochaine session", v["eyebrow"]
    assert_equal "Dans 2 jours", v["countdown"]
    assert_equal "#2 Tailler les groseilliers", v["heading"]
    assert_equal "vendredi 6 novembre 2026", v["dates"]
    assert_equal "RDV 10h · Parking de la gare", v["rdv"]
    assert_includes v["notes_html"], "<strong>ensemble</strong>"
    assert_equal [ "Bottes", "Gants" ], v.dig("practical", "packing")
    assert_includes v.dig("practical", "meals_html"), "Repas bio partagé"
    assert_equal [ "Fiche taille" ], v["documents"].map { _1["name"] }
    assert_match %r{\A/rails/active_storage/blobs/}, v["documents"].first["download_url"]

    assert_equal [ 1, 2, 3 ], f["sessions"].map { _1["index"] }
    assert_equal %w[past next upcoming], f["sessions"].map { _1.dig("pill", "key") }
    assert_equal [ "Passée", "Prochaine", "À venir" ], f["sessions"].map { _1.dig("pill", "label") }
    assert_equal passee.recordable.id, f["sessions"].first["id"]
    assert_nil f["sessions"].first["practical"], "aucun bloc rempli, aucune infos pratiques"

    assert_equal [ "Programme" ], f["general_documents"].map { _1["name"] }
    assert_equal false, f["documents_empty"]
    assert_equal({ "state" => "free", "label" => "Gratuite, rien à régler", "amounts" => nil }, f["registration"])
    assert_nil f["participants"], "le trombinoscope n'existe que si l'activité le partage"
    assert_match %r{\Ahttps://wa\.me/}, f["whatsapp_url"]
    assert_equal "/my/academy/#{a.id}", f["v1_href"]
  end

  test "la fiche : une seule session est la vedette même passée, pas de frise ; le trombinoscope quand il est partagé" do
    a = enroll(create_activity("Greffer ses fruitiers", Date.new(2026, 3, 15), Date.new(2026, 3, 15), academy_status: "done"))
    add_session(a, "", Time.zone.local(2026, 3, 15, 9))
    a.update!(share_participant_directory: true)

    f = fiche(a)
    assert_equal "Session passée", f.dig("featured", "eyebrow")
    assert_nil f.dig("featured", "countdown")
    assert_equal "Session 1", f.dig("featured", "heading")
    assert_nil f["progress"]
    assert_equal [], f["sessions"]
    assert f["documents_empty"]
    assert_equal [ "Camille Essai" ], f["participants"].map { _1["name"] }

    # Défense en profondeur : les coordonnées des autres ne sortent jamais vers un jeton.
    jeton = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    get "/api/v1/my/activities/#{a.id}", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_nil body.dig("member_activity", "participants")
  end

  test "la fiche : le texte riche sort assaini" do
    a = enroll(create_activity("Taille", Date.new(2026, 11, 1), Date.new(2026, 11, 1)))
    e = add_session(a, "Les outils", Time.zone.local(2026, 11, 6, 9)).recordable
    e.update!(notes: %(<p>Bonjour</p><script>alert(1)</script><a href="javascript:alert(2)">x</a><img src="x" onerror="alert(3)">),
              meals_info: %(<p onclick="alert(4)">Repas</p>))
    v = fiche(a)["featured"]
    assert_includes v["notes_html"], "Bonjour"
    assert_no_match(/<script|javascript:|onerror/, v["notes_html"])
    assert_includes v.dig("practical", "meals_html"), "Repas"
    assert_not_includes v.dig("practical", "meals_html"), "onclick"
  end

  test "la fiche : une activité d'un autre est introuvable ; le formateur seul est renvoyé vers sa page" do
    autre = create_activity("Pas pour moi", Date.new(2026, 11, 10), Date.new(2026, 11, 10))
    get "/api/v1/my/activities/#{autre.id}"
    assert_response :not_found

    autre.update!(facilitator_ids: [ Contact.pour_utilisateur!(@hub, @user).id ])
    assert_equal({ "id" => autre.id, "trainer_space" => "/my/trainer/#{autre.id}" }, fiche(autre))

    @member.member_enrollments.destroy_all
    get "/api/v1/my/activities/#{autre.id}"
    assert_response :forbidden
  end

  # ── L'avis sur une session (POST …/sessions/:session_id/feedback) ──

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  def avis(activity, entry, **params)
    post "/api/v1/my/activities/#{activity.id}/sessions/#{entry.id}/feedback", params: params, headers: ORIGINE, as: :json
  end

  test "l'avis : le formulaire sur une session commencée, l'envoi, puis l'avis rendu non modifiable" do
    a = enroll(create_activity("Taille des petits fruits", Date.new(2026, 11, 1), Date.new(2026, 11, 20)))
    passee = add_session(a, "Les outils", Time.zone.local(2026, 11, 1, 9)).recordable
    future = add_session(a, "Récolter", Time.zone.local(2026, 11, 20, 10)).recordable

    f = fiche(a)
    assert_equal [ { "state" => "open" }, nil ], f["sessions"].map { _1["feedback"] }, "jamais sur une session à venir"

    avis(a, future, rating: 5, would_recommend: true)
    assert_response :unprocessable_content
    assert_equal "future_session", body.dig("error", "code")
    avis(a, passee, rating: 6, would_recommend: true)
    assert_equal "invalid_rating", body.dig("error", "code")
    avis(a, passee, rating: 4)
    assert_equal "recommend_required", body.dig("error", "code")
    autre = add_session(create_activity("Autre", Date.new(2026, 11, 1), Date.new(2026, 11, 1)), "Ailleurs", Time.zone.local(2026, 11, 1, 9)).recordable
    avis(a, autre, rating: 4, would_recommend: true)
    assert_equal "invalid_session", body.dig("error", "code")
    assert_equal 0, SessionFeedback.count

    avis(a, passee, rating: 4, would_recommend: false, comment: "Trop court")
    assert_response :created
    assert_equal "Merci, ton avis a bien été enregistré.", body["notice"]
    retour = body.dig("member_activity", "sessions").first["feedback"]
    assert_equal({ "state" => "done", "rating" => 4, "would_recommend" => false, "comment" => "Trop court" }, retour)
    fb = SessionFeedback.sole
    assert_equal [ passee.id, 4, false ], [ fb.schedule_entry_id, fb.rating, fb.would_recommend ]
    assert_equal @member.id, fb.contact.member_id

    avis(a, passee, rating: 5, would_recommend: true)
    assert_response :conflict
    assert_equal "duplicate", body.dig("error", "code")
    assert_equal 1, SessionFeedback.count
  end

  test "l'avis : réservé aux inscrit·es ; refusé en prise d'identité" do
    menee = create_activity("Module greffe", Date.new(2026, 11, 1), Date.new(2026, 11, 1))
    entree = add_session(menee, "Greffe", Time.zone.local(2026, 11, 1, 9)).recordable
    enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    menee.update!(facilitator_ids: [ Contact.pour_utilisateur!(@hub, @user).id ])
    assert_nil fiche(menee).dig("featured", "feedback"), "un formateur non inscrit ne donne pas d'avis"
    avis(menee, entree, rating: 5, would_recommend: true)
    assert_response :not_found

    a = enroll(create_activity("Taille", Date.new(2026, 11, 1), Date.new(2026, 11, 1)))
    entry = add_session(a, "Les outils", Time.zone.local(2026, 11, 1, 9)).recordable
    admin = users(:two)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert_nil fiche(a).dig("featured", "feedback"), "on lit comme le membre, sans formulaire"
    avis(a, entry, rating: 5, would_recommend: true)
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
    assert_equal 0, SessionFeedback.count
  end
end
