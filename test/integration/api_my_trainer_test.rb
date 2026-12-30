require "test_helper"

# v2, l'Espace formateur (GET /api/v1/my/trainer et /my/trainer/:id), jumeau de
# `MySemisto::TrainerController` (dont `MySemistoTrainerSpaceTest` garde la
# vue). Ce que ce banc gèle : les ressources partagées par hub et par
# sous-dossier, les activités animées à venir puis passées, la page d'une
# activité (dates par séance, lieux, places confirmées, documents, gestes du
# formateur), et les refus (pas formateur, activité d'un autre, jeton).
# Personnes fictives.
class ApiMyTrainerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 11, 4, 9, 0)
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    sign_in_as @user
  end

  teardown { travel_back }

  def body = JSON.parse(response.body)

  def create_activity(name, first, last, **attrs)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: "confirmed", starts_on: first, ends_on: last, **attrs)
  end

  def former(activity)
    activity.update!(facilitator_ids: [ Contact.pour_utilisateur!(@hub, @user).id ])
    activity
  end

  def add_session(activity, title, starts_at, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") || activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule, recordable: ScheduleEntry.new(starts_at: starts_at, **attrs), title: title)
  end

  def inscrire(activity, email, status: "registered")
    contact = Contact.create!(hub: activity.hub, kind: "person", first_name: "Part", last_name: "Icipant", email: email)
    Recording.compose!(bucket: activity, creator: @user, parent: activity.participant_list_root(creator: @user),
                       recordable: Participant.new(contact: contact, status: status), title: "Part")
  end

  def academy_vault
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    project = Project.create!(hub: @hub, name: "Academy", kind: "circle", creator: @user, pole: pole, featured: true, access: "invite_only")
    project.project_memberships.create!(user: @user)
    project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  test "l'espace : les ressources partagées, puis les activités à venir et passées" do
    academy_vault
    folder = MySemisto::TrainerResources.new(@hub).ensure!(creator: @user)
    upload = Upload.new
    upload.file.attach(fixture_file_upload("sample.txt", "text/plain"))
    Recording.compose!(bucket: folder.bucket, creator: @user, parent: folder, recordable: upload, title: "Modèle PowerPoint")
    logos = Recording.compose!(bucket: folder.bucket, creator: @user, parent: folder, recordable: Vault.new, title: "Logos")
    Recording.compose!(bucket: folder.bucket, creator: @user, parent: logos, recordable: CloudLink.new(url: "https://drive.exemple.org/logos"), title: "Logos Semisto")

    upcoming = former(create_activity("Taille fruitière", Date.new(2026, 11, 20), Date.new(2026, 11, 21), max_participants: 12))
    add_session(upcoming, "Jour 1", Time.zone.local(2026, 11, 20, 9), location: "Ferme du Bois")
    add_session(upcoming, "Jour 2", Time.zone.local(2026, 11, 21, 9))
    inscrire(upcoming, "acompte@exemple.org", status: "confirmed")
    former(create_activity("Greffer", Date.new(2026, 3, 1), Date.new(2026, 3, 1), academy_status: "done"))
    create_activity("Pas la mienne", Date.new(2026, 11, 20), Date.new(2026, 11, 20))

    get "/api/v1/my/trainer"
    assert_response :success
    e = body["trainer_space"]
    assert_not e["several_hubs"]
    resources = e["resources"].sole
    assert_equal "Hub #{@hub.name}", resources["hub"]
    assert_equal [ nil, "Logos" ], resources["folders"].map { _1["title"] }
    file, link = resources["folders"].map { _1["items"].sole }
    assert_equal [ "Modèle PowerPoint", "file" ], file.values_at("name", "kind")
    assert_match %r{\A/rails/active_storage/blobs/.+disposition=attachment}, file["href"]
    assert_equal [ "Logos Semisto", "link", "https://drive.exemple.org/logos" ], link.values_at("name", "kind", "href")

    assert_equal %w[upcoming past], e["sections"].map { _1["key"] }
    assert_equal [ "À venir", "Passées" ], e["sections"].map { _1["label"] }
    card = e["sections"].first["activities"].sole
    assert_equal "Taille fruitière", card["name"]
    assert_equal "confirmed", card.dig("status", "key")
    assert_equal [ "2 séances", "Ferme du Bois", "/app/member/trainer/#{upcoming.id}" ], card.values_at("sessions", "place", "href")
    assert_match(/20.*21 nov\. 2026/, card["dates"])
    assert_equal "1 participant·e confirmé·e", card["confirmed"]
    assert_equal [ "Greffer" ], e["sections"].last["activities"].map { _1["name"] }
    assert_not_includes response.body, "Pas la mienne"
  end

  # 2026-12-16 (Michael) : une activité annulée, ou archivée avant d'avoir eu
  # lieu (statut resté « Planifiée »), ne s'annonce plus dans « À venir » ni
  # sur l'accueil (« Tu animes bientôt » lit cette section).
  test "l'espace : ni les activités annulées ni celles archivées avant d'avoir eu lieu" do
    former(create_activity("Taille fruitière", Date.new(2026, 11, 20), Date.new(2026, 11, 21)))
    former(create_activity("Annulée à venir", Date.new(2026, 12, 1), Date.new(2026, 12, 1), academy_status: "cancelled"))
    former(create_activity("Annulée passée", Date.new(2026, 3, 1), Date.new(2026, 3, 1), academy_status: "cancelled"))
    archived = former(create_activity("Archivée à venir", Date.new(2027, 5, 10), Date.new(2027, 5, 14), academy_status: "planned", status: "archived"))
    former(create_activity("Archivée passée", Date.new(2026, 3, 1), Date.new(2026, 3, 1), academy_status: "done", status: "archived"))

    get "/api/v1/my/trainer"
    assert_response :success
    sections = body["trainer_space"]["sections"].to_h { [ _1["key"], _1["activities"].map { |a| a["name"] } ] }
    assert_equal({ "upcoming" => [ "Taille fruitière" ], "past" => [ "Archivée passée" ] }, sections)

    get "/api/v1/my/trainer/#{archived.id}"
    assert_response :success
    assert_equal({ "key" => "archived", "label" => "Archivée", "color" => "#a89f92" }, body["trainer_activity"]["status"])
  end

  test "la page d'une activité : séances, lieux, places, documents et gestes du formateur" do
    a = former(create_activity("Taille fruitière", Date.new(2026, 11, 20), Date.new(2026, 11, 21), max_participants: 12))
    j1 = add_session(a, "Les outils", Time.zone.local(2026, 11, 20, 9), ends_at: Time.zone.local(2026, 11, 20, 17), location: "Ferme du Bois").recordable
    j1.update!(photo_album_url: "https://photos.exemple.org/j1")
    add_session(a, "Taille fruitière", Time.zone.local(2026, 11, 21, 9), cancelled_at: Time.current)
    inscrire(a, "acompte@exemple.org", status: "confirmed")
    inscrire(a, "attente@exemple.org")
    doc = TrainingDocument.new(name: "Programme", uploaded_by: "team", uploaded_at: Time.current, schedule_entry: j1)
    doc.file.attach(fixture_file_upload("sample.txt", "text/plain"))
    Recording.compose!(bucket: a, creator: @user, recordable: doc, title: "Programme")

    get "/api/v1/my/trainer/#{a.id}"
    assert_response :success
    p = body["trainer_activity"]
    assert_equal [ "Taille fruitière", nil, nil ], p.values_at("name", "experience_href", "dates")
    first, cancelled = p["sessions"]
    assert_match(/\AVendredi 20 novembre 2026, /, first["line"])
    assert_equal [ "Les outils", false, "https://photos.exemple.org/j1", "https://photos.exemple.org/j1" ], first.values_at("title", "cancelled", "album_url", "album_input")
    assert_equal [ nil, true, nil, nil ], cancelled.values_at("title", "cancelled", "album_url", "album_input"), "le titre égal au nom de l'activité se tait"
    assert_equal [ "Ferme du Bois" ], p["places"]
    # Une activité gratuite : aucune inscription n'attend d'acompte (`Academio::SeatCounts`).
    assert_equal "2 participant·es confirmé·es", p.dig("seats", "confirmed")
    assert_equal "sur 12 places", p.dig("seats", "capacity")
    assert_nil p.dig("seats", "awaiting")
    assert_empty p["general_documents"]
    block = p["session_documents"].sole
    assert_equal j1.id, block["session_id"]
    assert_match(/\ADocuments de la séance · Vendredi 20 novembre 2026/, block["label"])
    assert_equal [ doc.recording.id ], block["documents"].map { _1["id"] }
    assert_not p["documents_empty"]
    assert_equal [ j1.id ], p.dig("trainer_tools", "sessions").map { _1["id"] } - [ cancelled["id"] ]
    assert_nil p["cannot_upload"]
  end

  test "un formateur aussi inscrit lit sa page sans dépôt, avec la raison" do
    a = former(create_activity("Taille", Date.new(2026, 11, 20), Date.new(2026, 11, 20)))
    contact = Contact.pour_utilisateur!(@hub, @user)
    Recording.compose!(bucket: a, creator: @user, parent: a.participant_list_root(creator: @user), recordable: Participant.new(contact: contact, status: "registered"), title: "Moi")
    get "/api/v1/my/trainer/#{a.id}"
    p = body["trainer_activity"]
    assert_nil p["trainer_tools"]
    assert_match(/Tu es aussi inscrit·e/, p["cannot_upload"])
    assert p["documents_empty"]
  end

  test "refus : pas formateur 404 ; l'activité d'un autre 404 ; pas membre 403 ; un jeton sans projecto 403" do
    get "/api/v1/my/trainer"
    assert_response :not_found
    assert_equal "not_a_trainer", body.dig("error", "code")

    former(create_activity("Taille", Date.new(2026, 11, 20), Date.new(2026, 11, 20)))
    other = create_activity("Pas la mienne", Date.new(2026, 11, 20), Date.new(2026, 11, 20))
    get "/api/v1/my/trainer/#{other.id}"
    assert_response :not_found

    @member.member_enrollments.destroy_all
    get "/api/v1/my/trainer"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    token = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    reset!
    get "/api/v1/my/trainer", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  test "la fiche et la liste d'un formateur seul mènent à l'Espace formateur v2" do
    a = former(create_activity("Taille", Date.new(2026, 11, 20), Date.new(2026, 11, 20)))
    get "/api/v1/my/activities"
    assert_equal "/app/member/trainer", body.dig("member_activities", "trainer_space")
    get "/api/v1/my/activities/#{a.id}"
    assert_equal "/app/member/trainer/#{a.id}", body.dig("member_activity", "trainer_space")
  end
end
