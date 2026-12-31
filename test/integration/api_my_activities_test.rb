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

  def read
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
    in_progress = enroll(create_activity("Taille des petits fruits", Date.new(2026, 11, 3), Date.new(2026, 11, 5)))
    add_session(in_progress, "Jour 1", Time.zone.local(2026, 11, 3, 9))
    add_session(in_progress, "Jour 2", Time.zone.local(2026, 11, 4, 9))
    enroll(create_activity("Récolte des noix", Date.new(2027, 1, 20), Date.new(2027, 1, 20)))
    enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    enroll(create_activity("Greffer ses fruitiers", Date.new(2025, 3, 15), Date.new(2025, 3, 15), academy_status: "done"))
    enroll(create_activity("Annulée", Date.new(2026, 12, 1), Date.new(2026, 12, 1), academy_status: "cancelled"))
    create_activity("Pas pour moi", Date.new(2026, 11, 10), Date.new(2026, 11, 10))

    a = read
    assert_nil a["trainer_space"]
    assert_match %r{\Ahttps://wa\.me/}, a["whatsapp_url"]
    assert_equal %w[ongoing upcoming past], a["sections"].map { _1["key"] }
    assert_equal [ "En cours", "À venir", "Passées" ], a["sections"].map { _1["label"] }
    ongoing, upcoming, past = a["sections"].map { |s| s["activities"].map { _1["name"] } }
    assert_equal [ "Taille des petits fruits" ], ongoing
    assert_equal [ "Welcome Day", "Récolte des noix" ], upcoming, "la plus proche d'abord"
    assert_equal [ "Annulée", "Greffer ses fruitiers" ], past, "la plus récente d'abord"
    assert_not_includes a.to_json, "Pas pour moi"

    card = a["sections"].first["activities"].sole
    assert_equal in_progress.id, card["id"]
    assert_equal "confirmed", card.dig("status", "key")
    assert_equal I18n.t("academio.status.confirmed"), card.dig("status", "label")
    assert_equal "2 sessions", card["sessions"]
    assert_nil card["documents"]
    assert_equal false, card["album"]
    assert_equal "/app/member/activities/#{in_progress.id}", card["href"]
    assert_match(/\A3 nov\.\s–\s4 nov\.\s2026\z/, card["dates"], "les bornes des sessions, comme la v1")
    assert_equal "cancelled", a["sections"].last["activities"].first.dig("status", "key")
  end

  test "une inscription dans un autre hub se lit aussi" do
    enroll(create_activity("Stage en Catalogne", Date.new(2026, 11, 20), Date.new(2026, 11, 21), hub: hubs(:catalunya)))
    assert_equal [ "Stage en Catalogne" ], read["sections"].sole["activities"].map { _1["name"] }
  end

  test "aucune activité : aucune section" do
    a = read
    assert_nil a["trainer_space"]
    assert_equal [], a["sections"]
  end

  test "le formateur sans inscription est envoyé sur l'Espace formateur, avec une inscription il reste ici" do
    led = create_activity("Module greffe", Date.new(2026, 11, 20), Date.new(2026, 11, 20))
    led.update!(facilitator_ids: [ Contact.for_user!(@hub, @user).id ])
    a = read
    assert_equal "/app/member/trainer", a["trainer_space"]
    assert_equal [], a["sections"]

    enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    a = read
    assert_nil a["trainer_space"]
    assert_equal [ "Welcome Day", "Module greffe" ], a["sections"].sole["activities"].map { _1["name"] }
  end

  test "réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ; un jeton sans projecto 403" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/activities"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    get "/api/v1/my/activities"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/activities"
    assert_response :unauthorized

    token = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/activities", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  # ── La fiche (GET /api/v1/my/activities/:id), jumelle de `academy#show` ──

  def record_sheet(activity)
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
    past = add_session(a, "Les outils", Time.zone.local(2026, 11, 1, 9))
    featured = add_session(a, "Tailler les groseilliers", Time.zone.local(2026, 11, 6, 10))
    featured.recordable.update!(meeting_point: "Parking de la gare", day_program: "9h accueil, 10h taille", meals_info: "Repas bio partagé", packing_list: "Bottes\nGants", notes: "<p>On taille <strong>ensemble</strong>.</p>")
    add_session(a, "Récolter", Time.zone.local(2026, 11, 20, 10))
    add_document(a, "Programme")
    add_document(a, "Fiche taille", entry: featured.recordable)

    f = record_sheet(a)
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
    assert_equal "RDV 10h · Parking de la gare", v["appointment"]
    assert_includes v["notes_html"], "<strong>ensemble</strong>"
    assert_equal [ "Bottes", "Gants" ], v.dig("practical", "packing")
    assert_includes v.dig("practical", "meals_html"), "Repas bio partagé"
    assert_includes v.dig("practical", "day_program_html"), "9h accueil, 10h taille"
    assert_equal [ "Fiche taille" ], v["documents"].map { _1["name"] }
    assert_match %r{\A/rails/active_storage/blobs/}, v["documents"].first["download_url"]

    assert_equal [ 1, 2, 3 ], f["sessions"].map { _1["index"] }
    assert_equal %w[past next upcoming], f["sessions"].map { _1.dig("pill", "key") }
    assert_equal [ "Passée", "Prochaine", "À venir" ], f["sessions"].map { _1.dig("pill", "label") }
    assert_equal past.recordable.id, f["sessions"].first["id"]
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

    f = record_sheet(a)
    assert_equal "Session passée", f.dig("featured", "eyebrow")
    assert_nil f.dig("featured", "countdown")
    assert_equal "Session 1", f.dig("featured", "heading")
    assert_nil f["progress"]
    assert_equal [], f["sessions"]
    assert f["documents_empty"]
    assert_equal [ "Camille Essai" ], f["participants"].map { _1["name"] }

    # Défense en profondeur : les coordonnées des autres ne sortent jamais vers un jeton.
    token = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    get "/api/v1/my/activities/#{a.id}", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_nil body.dig("member_activity", "participants")
  end

  test "la fiche : le texte riche sort assaini" do
    a = enroll(create_activity("Taille", Date.new(2026, 11, 1), Date.new(2026, 11, 1)))
    e = add_session(a, "Les outils", Time.zone.local(2026, 11, 6, 9)).recordable
    e.update!(notes: %(<p>Bonjour</p><script>alert(1)</script><a href="javascript:alert(2)">x</a><img src="x" onerror="alert(3)">),
              meals_info: %(<p onclick="alert(4)">Repas</p>))
    v = record_sheet(a)["featured"]
    assert_includes v["notes_html"], "Bonjour"
    assert_no_match(/<script|javascript:|onerror/, v["notes_html"])
    assert_includes v.dig("practical", "meals_html"), "Repas"
    assert_not_includes v.dig("practical", "meals_html"), "onclick"
  end

  test "la fiche : une activité d'un autre est introuvable ; le formateur seul est renvoyé vers sa page" do
    other = create_activity("Pas pour moi", Date.new(2026, 11, 10), Date.new(2026, 11, 10))
    get "/api/v1/my/activities/#{other.id}"
    assert_response :not_found

    other.update!(facilitator_ids: [ Contact.for_user!(@hub, @user).id ])
    assert_equal({ "id" => other.id, "trainer_space" => "/app/member/trainer/#{other.id}" }, record_sheet(other))

    @member.member_enrollments.destroy_all
    get "/api/v1/my/activities/#{other.id}"
    assert_response :forbidden
  end

  # ── L'avis sur une session (POST …/sessions/:session_id/feedback) ──

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  def review(activity, entry, **params)
    post "/api/v1/my/activities/#{activity.id}/sessions/#{entry.id}/feedback", params: params, headers: ORIGIN, as: :json
  end

  test "l'avis : le formulaire sur une session commencée, l'envoi, puis l'avis rendu non modifiable" do
    a = enroll(create_activity("Taille des petits fruits", Date.new(2026, 11, 1), Date.new(2026, 11, 20)))
    past = add_session(a, "Les outils", Time.zone.local(2026, 11, 1, 9)).recordable
    future = add_session(a, "Récolter", Time.zone.local(2026, 11, 20, 10)).recordable

    f = record_sheet(a)
    assert_equal [ { "state" => "open" }, nil ], f["sessions"].map { _1["feedback"] }, "jamais sur une session à venir"

    review(a, future, rating: 5, would_recommend: true)
    assert_response :unprocessable_content
    assert_equal "future_session", body.dig("error", "code")
    review(a, past, rating: 6, would_recommend: true)
    assert_equal "invalid_rating", body.dig("error", "code")
    review(a, past, rating: 4)
    assert_equal "recommend_required", body.dig("error", "code")
    other = add_session(create_activity("Autre", Date.new(2026, 11, 1), Date.new(2026, 11, 1)), "Ailleurs", Time.zone.local(2026, 11, 1, 9)).recordable
    review(a, other, rating: 4, would_recommend: true)
    assert_equal "invalid_session", body.dig("error", "code")
    assert_equal 0, SessionFeedback.count

    review(a, past, rating: 4, would_recommend: false, comment: "Trop court")
    assert_response :created
    assert_equal "Merci, ton avis a bien été enregistré.", body["notice"]
    back = body.dig("member_activity", "sessions").first["feedback"]
    assert_equal({ "state" => "done", "rating" => 4, "would_recommend" => false, "comment" => "Trop court" }, back)
    fb = SessionFeedback.sole
    assert_equal [ past.id, 4, false ], [ fb.schedule_entry_id, fb.rating, fb.would_recommend ]
    assert_equal @member.id, fb.contact.member_id

    review(a, past, rating: 5, would_recommend: true)
    assert_response :conflict
    assert_equal "duplicate", body.dig("error", "code")
    assert_equal 1, SessionFeedback.count
  end

  test "l'avis : réservé aux inscrit·es ; refusé en prise d'identité" do
    led = create_activity("Module greffe", Date.new(2026, 11, 1), Date.new(2026, 11, 1))
    the_entry = add_session(led, "Greffe", Time.zone.local(2026, 11, 1, 9)).recordable
    enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    led.update!(facilitator_ids: [ Contact.for_user!(@hub, @user).id ])
    assert_nil record_sheet(led).dig("featured", "feedback"), "un formateur non inscrit ne donne pas d'avis"
    review(led, the_entry, rating: 5, would_recommend: true)
    assert_response :not_found

    a = enroll(create_activity("Taille", Date.new(2026, 11, 1), Date.new(2026, 11, 1)))
    entry = add_session(a, "Les outils", Time.zone.local(2026, 11, 1, 9)).recordable
    admin = users(:two)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert_nil record_sheet(a).dig("featured", "feedback"), "on lit comme le membre, sans formulaire"
    review(a, entry, rating: 5, would_recommend: true)
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
    assert_equal 0, SessionFeedback.count
  end

  # ── Le covoiturage (PATCH …/carpooling, POST …/carpooling/contact) ──

  def transient(activity, first_name, carpooling:, email: "#{first_name.downcase}@exemple.org", city: nil)
    contact = Contact.create!(hub: activity.hub, kind: "person", first_name: first_name, last_name: "Fictif", email: email)
    participant = Participant.new(contact: contact, status: "registered", carpooling: carpooling, departure_city: city.to_s)
    Recording.compose!(bucket: activity, creator: @user, parent: activity.participant_list_root(creator: @user), recordable: participant, title: first_name)
    participant
  end

  def trip(activity, **params)
    patch "/api/v1/my/activities/#{activity.id}/carpooling", params: params, headers: ORIGIN, as: :json
  end

  def contact_member(activity, **params)
    post "/api/v1/my/activities/#{activity.id}/carpooling/contact", params: params, headers: ORIGIN, as: :json
  end

  test "le covoiturage : mon trajet, les listes anonymisées, la mise à jour" do
    a = enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    transient(a, "Dominique", carpooling: "offering", city: "Namur")
    transient(a, "Sacha", carpooling: "seeking", email: nil)
    transient(a, "Noa", carpooling: "none")

    c = record_sheet(a)["carpooling"]
    assert c["can_act"]
    assert_equal({ "place" => "Non renseigné", "status" => { "key" => "none", "label" => "Pas de covoiturage", "color" => "#a89f92" },
                   "city" => "", "postal_code" => "", "country" => "BE" }, c["mine"])
    assert_equal %w[none offering seeking], c["options"].map { _1["key"] }
    assert_equal %w[BE FR LU NL DE CH], c["countries"].map { _1["code"] }
    assert_equal "Conducteur disponible (1)", c.dig("drivers", "title")
    assert_equal [ { "first_name" => "Dominique", "place" => "Namur", "contactable" => true } ], c.dig("drivers", "riders").map { _1.except("id") }
    assert_equal [ { "first_name" => "Sacha", "place" => "Non renseigné", "contactable" => false } ], c.dig("seekers", "riders").map { _1.except("id") }
    assert_not_includes c.to_json, "@exemple.org", "jamais d'adresse"
    assert_not_includes c.to_json, "Fictif", "jamais le nom de famille"

    trip(a, carpooling: "seeking", departure_city: "Liège", departure_postal_code: "4000", departure_country: "FR")
    assert_response :success
    assert_equal "Ton trajet a été mis à jour.", body["notice"]
    assert_equal "Liège (4000), France", body.dig("member_activity", "carpooling", "mine", "place")
    assert_equal "seeking", body.dig("member_activity", "carpooling", "mine", "status", "key")
    me = MySemisto::MemberParticipant.for(@member, a)
    assert_equal %w[seeking Liège 4000 FR], [ me.carpooling, me.departure_city, me.departure_postal_code, me.departure_country ]

    me.update!(departure_country: "Espagne")
    assert_equal "BE", record_sheet(a).dig("carpooling", "mine", "country"), "un pays hors liste retombe sur la Belgique, comme le select v1"
    trip(a, carpooling: "seeking", departure_city: "Liège", departure_postal_code: "4000", departure_country: "BE")
    assert_response :success
    assert_equal "BE", me.reload.departure_country

    trip(a, carpooling: "taxi")
    assert_response :unprocessable_content
    assert_equal "invalid_option", body.dig("error", "code")
    trip(a, carpooling: "offering", departure_country: "US")
    assert_response :unprocessable_content
    assert_equal "invalid_country", body.dig("error", "code")
    assert_equal "seeking", me.reload.carpooling, "un refus n'écrit rien"
  end

  test "le covoiturage : absent d'une activité passée et pour un non-inscrit" do
    past = enroll(create_activity("Greffer", Date.new(2026, 10, 1), Date.new(2026, 10, 1)))
    assert_nil record_sheet(past)["carpooling"]
    led = create_activity("Module greffe", Date.new(2026, 11, 8), Date.new(2026, 11, 8))
    enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    led.update!(facilitator_ids: [ Contact.for_user!(@hub, @user).id ])
    assert_nil record_sheet(led)["carpooling"]
    trip(led, carpooling: "offering")
    assert_response :not_found
    contact_member(led, participant_id: transient(led, "Dominique", carpooling: "offering").id, message: "Bonjour")
    assert_response :not_found
  end

  test "le relais : le message part par e-mail, sans adresse dans l'API ; une cible hors activité est introuvable" do
    a = enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    dominique = transient(a, "Dominique", carpooling: "offering")
    sacha = transient(a, "Sacha", carpooling: "seeking", email: nil)
    elsewhere = transient(create_activity("Autre", Date.new(2026, 11, 8), Date.new(2026, 11, 8)), "Alex", carpooling: "offering")
    me = MySemisto::MemberParticipant.for(@member, a)

    contact_member(a, participant_id: dominique.id, message: "  ")
    assert_response :unprocessable_content
    assert_equal "empty_message", body.dig("error", "code")
    without_carpool = transient(a, "Noa", carpooling: "none")
    [ elsewhere, sacha, me, without_carpool ].each do |target|
      contact_member(a, participant_id: target.id, message: "Bonjour")
      assert_response :not_found
    end
    assert_no_enqueued_emails { contact_member(a, participant_id: "1 OR 1=1", message: "Bonjour") }
    assert_response :not_found

    assert_enqueued_email_with MySemistoMailer, :carpooling_message,
                               params: nil,
                               args: [ { activity: a, from_participant: me, to_participant: dominique, reply_to: @member.email, message: "Je passe par Namur" } ] do
      contact_member(a, participant_id: dominique.id, message: " Je passe par Namur ")
    end
    assert_response :accepted
    assert_equal({ "notice" => "Message envoyé" }, body)
  end

  test "le covoiturage : refusé en prise d'identité, et la fiche ne propose aucun geste" do
    a = enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    dominique = transient(a, "Dominique", carpooling: "offering")
    admin = users(:two)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    c = record_sheet(a)["carpooling"]
    assert_not c["can_act"]
    assert_not c.dig("drivers", "riders").first["contactable"]
    trip(a, carpooling: "offering")
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
    assert_no_enqueued_emails { contact_member(a, participant_id: dominique.id, message: "Bonjour") }
    assert_response :forbidden
  end

  test "le relais : un geste de l'écran, jamais d'un jeton ; 10 messages par 10 minutes" do
    a = enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    dominique = transient(a, "Dominique", carpooling: "offering")
    token = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    assert_no_enqueued_emails do
      post "/api/v1/my/activities/#{a.id}/carpooling/contact", params: { participant_id: dominique.id, message: "Bonjour" },
                                                               headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }, as: :json
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")

    MySemisto::CarpoolingParticipants::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    10.times do
      contact_member(a, participant_id: dominique.id, message: "")
      assert_response :unprocessable_content
    end
    assert_no_enqueued_emails { contact_member(a, participant_id: dominique.id, message: "Bonjour") }
    assert_response :too_many_requests
    assert_equal "rate_limited", body.dig("error", "code")
    assert_equal "Trop de demandes en peu de temps (plafond anti-abus), rien n'est parti.", body.dig("error", "message")
  ensure
    MySemisto::CarpoolingParticipants::Cadence.backend = nil
  end

  # ── Les gestes du formateur (dépôt, retrait, album : `can_upload?`) ──

  # Réservé comme le fait l'écran : pour MOI, dans mon hub courant (`POST /direct_uploads` sans X-Hub-Id).
  def upload(name = "programme.txt", bytes = "Programme fictif")
    get "/api/v1/me"
    hub = Hub.find(body.dig("me", "current_hub", "id"))
    blob = ApiDirectUpload.reserve!(user: @user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "text/plain")
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  # Formateur ET accès accordé, sans inscription : la fiche s'ouvre, avec les gestes.
  def reader_trainer!(activity)
    contact = Contact.for_user!(@hub, @user)
    activity.update!(facilitator_ids: [ contact.id ], access_contact_ids: [ contact.id ])
    activity
  end

  test "le formateur sur la fiche : déposer, retirer, l'album d'une session" do
    a = reader_trainer!(create_activity("Taille", Date.new(2026, 11, 8), Date.new(2026, 11, 9)))
    j1 = add_session(a, "Les outils", Time.zone.local(2026, 11, 8, 9)).recordable
    add_session(a, "La coupe", Time.zone.local(2026, 11, 9, 9))

    f = record_sheet(a)
    assert_nil f["trainer_space"]
    assert_equal 200.megabytes, f.dig("trainer_tools", "max_bytes")
    assert_equal [ "Les outils · 8 nov. 2026", "La coupe · 9 nov. 2026" ], f.dig("trainer_tools", "sessions").map { _1["label"] }
    assert_equal [ "", "" ], f["sessions"].map { _1["album_input"] }

    assert_enqueued_jobs 1, only: SlackNotificationJob do
      post "/api/v1/my/activities/#{a.id}/documents", params: { files: [ upload ], session_id: j1.id, name: "Programme" }, headers: ORIGIN, as: :json
      end
    assert_response :created
    assert_equal({ "count" => 1, "notice" => "1 document ajouté." }, body)
    doc = TrainingDocument.find_by!(name: "Programme")
    assert_equal [ "Programme", "trainer", j1.id ], [ doc.name, doc.uploaded_by, doc.schedule_entry_id ]
    assert_equal [ doc.recording.id ], record_sheet(a)["sessions"].first["documents"].map { _1["id"] }

    # Un même fichier ne porte qu'un document : doublon du lot fondu, blob déjà attaché refusé.
    double = upload("double.txt", "Deux fois")
    post "/api/v1/my/activities/#{a.id}/documents", params: { files: [ double, double ] }, headers: ORIGIN, as: :json
    assert_equal 1, body["count"]
    assert_no_difference -> { TrainingDocument.count } do
      post "/api/v1/my/activities/#{a.id}/documents", params: { files: [ double ] }, headers: ORIGIN, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "upload_already_used", body.dig("error", "code")
    TrainingDocument.find_by!(name: "double.txt").recording.trash!

    post "/api/v1/my/activities/#{a.id}/documents", params: { files: [] }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal [ "deposit_refused", "Veuillez choisir au moins un fichier." ], [ body.dig("error", "code"), body.dig("error", "message") ]
    post "/api/v1/my/activities/#{a.id}/documents", params: { files: [ "pas-un-signed-id" ] }, headers: ORIGIN, as: :json
    assert_equal "invalid_signed_id", body.dig("error", "code")

    other = create_activity("Autre", Date.new(2026, 11, 8), Date.new(2026, 11, 8))
    foreign = add_document(other, "Ailleurs")
    delete "/api/v1/my/activities/#{a.id}/documents/#{foreign.recording.id}", headers: ORIGIN
    assert_response :not_found
    delete "/api/v1/my/activities/#{a.id}/documents/#{doc.recording.id}", headers: ORIGIN
    assert_response :success
    assert_equal "Document supprimé.", body["notice"]
    assert_equal "trashed", doc.recording.reload.status
    assert_empty record_sheet(a)["sessions"].first["documents"]

    patch "/api/v1/my/activities/#{a.id}/sessions/#{j1.id}/album", params: { photo_album_url: " https://photos.exemple.org/album " }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Album photo mis à jour.", body["notice"]
    s1 = record_sheet(a)["sessions"].first
    assert_equal [ "https://photos.exemple.org/album", "https://photos.exemple.org/album" ], [ s1["album_url"], s1["album_input"] ]
    patch "/api/v1/my/activities/#{a.id}/sessions/#{j1.id}/album", params: { photo_album_url: "pas un lien" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_album", body.dig("error", "code")
    patch "/api/v1/my/activities/#{a.id}/sessions/#{j1.id}/album", params: { photo_album_url: "" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_nil j1.reload.photo_album_url
    other_session = add_session(other, "Ailleurs", Time.zone.local(2026, 11, 8, 9)).recordable
    patch "/api/v1/my/activities/#{a.id}/sessions/#{other_session.id}/album", params: { photo_album_url: "" }, headers: ORIGIN, as: :json
    assert_response :not_found
  end

  test "les gestes du formateur : pas pour un·e inscrit·e ni un simple accès ; oui pour le formateur seul ; refusés en prise d'identité" do
    registered = enroll(create_activity("Welcome Day", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    reader_trainer!(registered)
    assert_nil record_sheet(registered)["trainer_tools"], "un inscrit qui forme aussi n'a pas le dépôt (AC-2)"
    entry = add_session(registered, "Accueil", Time.zone.local(2026, 11, 8, 9)).recordable
    assert_nil record_sheet(registered).dig("featured", "album_input")
    patch "/api/v1/my/activities/#{registered.id}/sessions/#{entry.id}/album", params: { photo_album_url: "" }, headers: ORIGIN, as: :json
    assert_response :not_found

    accedee = create_activity("Lecture", Date.new(2026, 11, 8), Date.new(2026, 11, 8))
    accedee.update!(access_contact_ids: [ Contact.for_user!(@hub, @user).id ])
    assert_nil record_sheet(accedee)["trainer_tools"]
    post "/api/v1/my/activities/#{accedee.id}/documents", params: { files: [ upload ] }, headers: ORIGIN, as: :json
    assert_response :not_found

    single = create_activity("Module greffe", Date.new(2026, 11, 8), Date.new(2026, 11, 8))
    single.update!(facilitator_ids: [ Contact.for_user!(@hub, @user).id ])
    post "/api/v1/my/activities/#{single.id}/documents", params: { files: [ upload ] }, headers: ORIGIN, as: :json
    assert_response :created, "l'Espace formateur dépose par la même porte"

    a = reader_trainer!(create_activity("Taille", Date.new(2026, 11, 8), Date.new(2026, 11, 8)))
    admin = users(:two)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert_nil record_sheet(a)["trainer_tools"], "on lit comme le membre, sans geste"
    delete "/api/v1/my/activities/#{a.id}/documents/1", headers: ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
  end

  # Repris de `MySemistoAuthorizationMatrixTest` (ISC-215), dont la page v1 renvoie
  # désormais vers l'écran React : l'avis d'un·e autre inscrit·e ne sort jamais dans MA fiche.
  test "l'avis d'un autre inscrit n'apparaît jamais dans ma fiche" do
    a = enroll(create_activity("Partagée", Date.new(2026, 11, 1), Date.new(2026, 11, 20)))
    # B n'est pas dans l'équipe du projet : l'activité est ouverte à tout le hub, sinon l'écriture
    # de son avis est refusée (403 `read_only_project`) avant même la règle qu'on mesure ici.
    a.update!(access: "all_access")
    past = add_session(a, "Les outils", Time.zone.local(2026, 11, 1, 9)).recordable
    add_session(a, "Récolter", Time.zone.local(2026, 11, 20, 10)) # la fiche ne liste les sessions qu'à partir de deux
    other_user = users(:two)
    enroll(a, member: other_user.member)

    sign_in_as other_user
    review(a, past, rating: 5, would_recommend: true, comment: "SECRET-DE-B")
    assert_response :created

    sign_in_as @user
    f = record_sheet(a)
    assert_not_includes response.body, "SECRET-DE-B"
    assert_equal [ { "state" => "open" }, nil ], f["sessions"].map { _1["feedback"] }, "mon avis reste à donner : celui de B n'est pas le mien"
  end
end
