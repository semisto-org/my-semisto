require "test_helper"

# v2 : le composer d'événement (`/app/events/new`, `/app/events/:id/edit`).
# Ce banc gèle :
# - ce qu'il LIT (`GET /api/v1/my/events/new` et `/my/events/:id/edit`) : les
#   calendriers cibles de la v1, les personnes, la récurrence, les types de
#   réunion, et la garde (un hub qui n'est pas le mien, un événement jeté : 404) ;
# - que ses ÉCRITURES (les portes existantes, `POST /calendar/events`, `PATCH`
#   et `DELETE /recordings/:id/schedule_entry`) honorent la portée sur une
#   OCCURRENCE (« cet événement », « et les suivants », « toute la série »), et
#   que la règle des occurrences détachées ou purgées (v1 #1892) tient : une
#   date qu'on a sortie de la série n'est jamais reposée.
class ApiMyEventsTest < ActionDispatch::IntegrationTest
  ECRIRE = { "Origin" => "http://www.example.com" }.freeze
  TITRE = "Point du verger"

  setup do
    travel_to Time.zone.local(2026, 10, 26, 12, 30)
    @moi = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @moi
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger partagé", kind: "circle", creator: @moi, access: "invite_only")
    @collegue = users(:two)
    [ @moi, @collegue ].each { |u| @projet.project_memberships.create!(user: u) }
    @calendrier = @projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
  end

  teardown { travel_back }

  def ecrire(methode, chemin, corps = {}, hub: @hub)
    send(methode, "/api/v1#{chemin}", params: corps, as: :json, headers: ECRIRE.merge("X-Hub-Id" => hub.id.to_s))
  end

  def creer_serie
    ecrire(:post, "/calendar/events", {
      target_project_id: @projet.id.to_s, organizers_in_participants: "1",
      schedule_entry: { title: TITRE, starts_at: "2026-11-04T09:00", ends_at: "2026-11-04T10:30", all_day: false,
                        recurrence: "weekly", meeting_mode: true, organizer_ids: [ @moi.id ], participant_ids: [ @moi.id, @collegue.id ] }
    })
    assert_response :created
    perform_enqueued_jobs
    @serie = ScheduleEntry.find_by!(recurrence_role: "series")
  end

  def occurrence_du(jour) = @serie.series_instances.reload.find { |i| i.starts_at.to_date == jour }

  def actives_du(jour)
    ScheduleEntry.joins(:recording).merge(Recording.active)
                 .where(recurrence_role: %w[instance standalone]).where(starts_at: jour.all_day)
  end

  # ── Lecture ────────────────────────────────────────────────────────────────

  test "new : calendrier unique, l'agenda du hub seul, le pôle du projet d'où l'on vient, et la date demandée à 9 h" do
    pole = @hub.poles.create!(label: "Jardin des exemples", enabled: true)
    @projet.update!(pole: pole)
    get "/api/v1/my/events/new", params: { date: "2026-11-12", target_project_id: @projet.id }
    assert_response :success
    c = response.parsed_body["composer"]

    assert_equal [ "hub" ], c["targets"].map { |t| t["value"] }, "on ne demande plus dans quel projet ranger l'événement"
    assert_equal "hub", c["target"]
    assert_equal pole.id.to_s, c["pole_id"], "le pôle du projet d'où l'on compose est prérempli"
    assert_includes c["poles"], { "value" => pole.id.to_s, "label" => "Jardin des exemples" }
    assert_equal({ "date" => "2026-11-12", "time" => "09:00" }, c["starts"])
    assert_equal({ "date" => "2026-11-12", "time" => "10:00" }, c["ends"])
    assert_includes c["people"].map { |p| p["id"] }, @collegue.id
    assert_equal ScheduleEntry::RECURRENCES, c["recurrences"].map { |r| r["value"] }
    assert_equal "Ne pas répéter", c["recurrences"].first["label"]
    assert_equal false, c["no_project"]
    assert_equal @hub.id, c["hub"]["id"]
    assert_equal [ @moi.id ], c["organizer_ids"], "à l'ouverture, je m'organise"
    assert_equal [ @moi.id ], c["participant_ids"], "à l'ouverture, je participe"
  end

  test "new avec next_from : prérempli du type et des personnes de l'édition terminée, date laissée vide" do
    type = @hub.meeting_types.create!(name: "Cercle du verger")
    rec = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Cercle du verger : octobre",
                             recordable: ScheduleEntry.new(starts_at: 3.days.ago, ends_at: 3.days.ago + 1.hour, meeting_type: type))
    entry = rec.recordable
    entry.designate_organizers!([ @moi.id ])
    entry.designate_participants!([ @moi.id, @collegue.id ])

    get "/api/v1/my/events/new", params: { next_from: rec.id }
    assert_nil response.parsed_body.dig("composer", "prefill"), "an edition that has not ended offers nothing"

    entry.update_columns(meeting_started_at: 3.days.ago, meeting_ended_at: 3.days.ago + 1.hour)
    get "/api/v1/my/events/new", params: { next_from: rec.id }
    c = response.parsed_body["composer"]
    assert_equal "Cercle du verger", c.dig("prefill", "title")
    assert_equal type.id, c.dig("prefill", "meeting_type_id")
    assert_equal [ @moi.id ], c.dig("prefill", "organizer_ids")
    assert_equal [ @moi.id, @collegue.id ].sort, c.dig("prefill", "participant_ids").sort
    assert_equal "hub", c["target"], "the next edition goes to the hub agenda, like every event"
    assert_equal false, c.dig("prefill", "all_day")

    entry.update_columns(all_day: true)
    get "/api/v1/my/events/new", params: { next_from: rec.id }
    assert_equal true, response.parsed_body.dig("composer", "prefill", "all_day"), "an all-day edition is followed by an all-day edition"

    get "/api/v1/my/events/new"
    assert_nil response.parsed_body.dig("composer", "prefill")
  end

  test "new : une cible hors de mes calendriers retombe sur l'agenda du hub, sans pôle" do
    ailleurs = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @collegue, access: "invite_only")
    ailleurs.project_memberships.create!(user: @collegue)
    get "/api/v1/my/events/new", params: { target_project_id: ailleurs.id }
    c = response.parsed_body["composer"]
    assert_equal "hub", c["target"]
    assert_not_includes c["targets"].map { |t| t["value"] }, ailleurs.id.to_s
    assert_nil c["pole_id"]
  end

  test "edit : la fiche de l'occurrence, sa série en lecture, et le hub où écrire" do
    creer_serie
    occ = occurrence_du(Date.new(2026, 11, 18))
    get "/api/v1/my/events/#{occ.recording.id}/edit"
    assert_response :success
    e = response.parsed_body["event"]

    assert_equal TITRE, e["title"]
    assert_equal({ "date" => "2026-11-18", "time" => "09:00" }, e["starts"])
    assert_equal({ "date" => "2026-11-18", "time" => "10:30" }, e["ends"])
    assert e["in_series"]
    assert_equal "Toutes les semaines", e["recurrence_label"]
    assert_equal @hub.id, e["hub_id"]
    assert_equal @hub.hq_project.id, e["project_id"], "composé depuis un projet, l'événement vit dans l'agenda du hub"
    assert_equal [], e["projects"], "un événement ne change plus de projet"
    assert e["can_write"]
    assert e["meeting_mode"]
    assert_equal false, e["public_registrations"]
    assert_equal "", e["location"]
    assert_nil e["video_url"]
  end

  test "edit : public_registrations suit EventRegistrationForm#enabled" do
    rec = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Chantier",
                             recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 20, 9)))
    get "/api/v1/my/events/#{rec.id}/edit"
    assert_equal false, response.parsed_body.dig("event", "public_registrations")

    rec.recordable.create_registration_form!(enabled: true)
    get "/api/v1/my/events/#{rec.id}/edit"
    assert_equal true, response.parsed_body.dig("event", "public_registrations")

    rec.recordable.registration_form.update!(enabled: false)
    get "/api/v1/my/events/#{rec.id}/edit"
    assert_equal false, response.parsed_body.dig("event", "public_registrations")
  end

  test "créer / éditer : public_registrations ouvre ou ferme le formulaire d'inscription" do
    ecrire(:post, "/calendar/events", {
      target_project_id: @projet.id.to_s, organizers_in_participants: "1",
      schedule_entry: { title: "Journée bénévoles", starts_at: "2026-12-01T09:00", ends_at: "2026-12-01T17:00",
                        all_day: false, meeting_mode: false, participant_ids: [ @moi.id ],
                        organizer_ids: [ @moi.id ], public_registrations: true }
    })
    assert_response :created
    entry = ScheduleEntry.order(:id).last
    assert entry.registration_form&.enabled?, "cocher crée et ouvre le formulaire"

    ecrire(:patch, "/recordings/#{entry.recording.id}/schedule_entry", {
      recurring_scope: "this",
      schedule_entry: { title: "Journée bénévoles", starts_at: "2026-12-01T09:00", ends_at: "2026-12-01T17:00",
                        all_day: false, public_registrations: false }
    })
    assert_response :success
    assert_not entry.reload.registration_form.enabled?, "décocher ferme sans détruire"
    assert entry.registration_form.present?

    ecrire(:patch, "/recordings/#{entry.recording.id}/schedule_entry", {
      recurring_scope: "this",
      schedule_entry: { title: "Journée bénévoles", starts_at: "2026-12-01T09:00", ends_at: "2026-12-01T17:00",
                        all_day: false, public_registrations: true }
    })
    assert_response :success
    assert entry.reload.registration_form.enabled?
  end

  # The composer shows the place alone; the Meet URL rides in `video_url` so a
  # place-only edit can put it back without wiping « Rejoindre ».
  test "edit : le lieu sans le lien visio, et le lien à part" do
    meet = "https://meet.google.com/abc-defg-hij"
    rec = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Visite",
                             recordable: ScheduleEntry.new(
                               starts_at: Time.zone.local(2026, 11, 3, 9),
                               location: "Salle du bas · #{meet}"
                             ))

    get "/api/v1/my/events/#{rec.id}/edit"
    assert_response :success
    e = response.parsed_body["event"]
    assert_equal "Salle du bas", e["location"]
    assert_equal meet, e["video_url"]
  end

  test "edit : le pôle de l'événement et les pôles du hub à choisir" do
    pole = @hub.poles.create!(label: "Jardin des exemples", enabled: true)
    eteint = @hub.poles.create!(label: "Pôle éteint", enabled: false)
    rec = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Taille",
                             recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9), pole: pole))

    get "/api/v1/my/events/#{rec.id}/edit"
    assert_response :success
    e = response.parsed_body["event"]
    assert_equal pole.id.to_s, e["pole_id"]
    assert_includes e["poles"], { "value" => pole.id.to_s, "label" => "Jardin des exemples" }
    assert_not_includes e["poles"].map { |p| p["value"] }, eteint.id.to_s, "un pôle éteint ne se choisit pas"
  end

  test "edit : un événement d'un autre de mes hubs se lit avec son hub" do
    ailleurs = hubs(:catalunya)
    assert @moi.memberships.exists?(hub: ailleurs)
    projet = Project.create!(hub: ailleurs, name: "Hort", kind: "circle", creator: @moi, access: "invite_only")
    projet.project_memberships.create!(user: @moi)
    cal = projet.install_tool!(kind: "schedule", name: "Calendari", creator: @moi).root_recording
    rec = Recording.compose!(bucket: projet, creator: @moi, parent: cal, title: "Plantació",
                             recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9)))

    get "/api/v1/my/events/#{rec.id}/edit"
    assert_response :success
    assert_equal ailleurs.id, response.parsed_body.dig("event", "hub_id")
    assert_not response.parsed_body.dig("event", "in_series")
  end

  test "edit : un événement d'un hub qui n'est pas le mien, ou jeté, répond 404" do
    etranger = hubs(:catalunya)
    memberships(:one_catalunya).delete
    etranger.memberships.create!(user: @collegue, role: "admin")
    rec = Current.set(user: @collegue, hub: etranger) do
      projet = Project.create!(hub: etranger, name: "Secret", kind: "circle", creator: @collegue, access: "invite_only")
      projet.project_memberships.create!(user: @collegue)
      cal = projet.install_tool!(kind: "schedule", name: "Calendari", creator: @collegue).root_recording
      Recording.compose!(bucket: projet, creator: @collegue, parent: cal, title: "Secret",
                         recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9)))
    end
    get "/api/v1/my/events/#{rec.id}/edit"
    assert_response :not_found

    jete = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Jeté",
                              recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9)))
    jete.trash!
    get "/api/v1/my/events/#{jete.id}/edit"
    assert_response :not_found
  end

  test "new et edit : les personnes proposées sont les humains du projet, jamais Nova (règle du composer v1, #876)" do
    nova = User.nova
    @projet.project_memberships.find_or_create_by!(user: nova)
    rec = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Taille",
                             recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9)))

    get "/api/v1/my/events/new", params: { target_project_id: @projet.id }
    ids = response.parsed_body.dig("composer", "people").map { |p| p["id"] }
    assert_includes ids, @moi.id
    assert_not_includes ids, nova.id, "Nova n'entre pas dans le catalogue de candidats"

    get "/api/v1/my/events/#{rec.id}/edit"
    ids = response.parsed_body.dig("event", "people").map { |p| p["id"] }
    assert_includes ids, @collegue.id
    assert_not_includes ids, nova.id
  end

  # ── La logistique d'une activité Academy (v1 `_form`, `show_logistics`) ─────

  def activite_academy
    @activite_academy ||= begin
      activite = Project.create!(hub: @hub, name: "Stage de taille", kind: "academy", creator: @moi)
      activite.project_memberships.create!(user: @moi)
      activite.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi)
      activite
    end
  end

  def calendrier_academy = activite_academy.tools.find_by!(kind: "schedule").root_recording

  test "new : chaque cible dit si c'est une activité Academy, et les animateurs sont les contacts Academy du hub, jamais ceux d'un autre hub" do
    iris = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    iris.ranger_dans_academy!
    passant = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Passant") # pas dans l'annuaire Academy
    ailleurs = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Ailleurs", last_name: "Etranger")
    ailleurs.ranger_dans_academy!
    activite_academy

    get "/api/v1/my/events/new"
    assert_response :success
    c = response.parsed_body["composer"]
    assert_equal [ { "value" => "hub", "label" => "Agenda du hub", "academy" => false } ], c["targets"],
                 "calendrier unique : les séances Academy se composent depuis leur session, jamais ici"
    assert_equal [], c["facilitators"], "pas de logistique dans l'Agenda du hub, l'annuaire Academy ne sort pas"
    assert iris && passant && ailleurs
  end

  test "new : sans aucune cible Academy, l'annuaire Academy ne sort pas (animateurs vides), même avec des contacts rangés dedans" do
    iris = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    iris.ranger_dans_academy!
    # Une activité Academy sur invitation dont la personne (un membre simple, pas un admin du hub) n'est pas membre
    # n'est pas une de ses cibles.
    cachee = Project.create!(hub: @hub, name: "Stage caché", kind: "academy", creator: @moi, access: "invite_only")
    cachee.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi)
    sign_in_as @collegue
    post switch_hub_path(@hub)

    get "/api/v1/my/events/new"
    assert_response :success
    c = response.parsed_body["composer"]
    assert_not_includes c["targets"].map { |t| t["academy"] }, true
    assert_equal [], c["facilitators"]
  end

  test "edit : l'événement d'un projet ordinaire, pour qui n'écrit dans aucune activité Academy, ne laisse pas sortir l'annuaire (animateurs vides)" do
    iris = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    iris.ranger_dans_academy!
    Project.create!(hub: @hub, name: "Stage caché", kind: "academy", creator: @moi, access: "invite_only")
    rec = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Taille",
                             recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9)))
    sign_in_as @collegue
    post switch_hub_path(@hub)

    get "/api/v1/my/events/#{rec.id}/edit"
    assert_response :success
    e = response.parsed_body["event"]
    assert_not_includes e["projects"].map { |p| p["academy"] }, true
    assert_equal [], e["facilitators"]
  end

  test "edit : la logistique d'une séance se lit, le projet dit qu'il est Academy, un animateur déjà choisi reste proposé" do
    iris = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    iris.ranger_dans_academy!
    ancien = @hub.contacts.create!(kind: "person", first_name: "Ancien", last_name: "Animateur") # plus dans l'annuaire, mais choisi
    passant = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Passant")
    rec = Recording.compose!(bucket: activite_academy, creator: @moi, parent: calendrier_academy, title: "Jour 1",
                             recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9)))
    rec.recordable.update!(meeting_point: "8h30 au parking", day_program: "<div>9h accueil, 9h30 greffe</div>", accommodation_info: "<div>Gîte des 4 Sources</div>",
                           meals_info: "Repas partagé", packing_list: "Bottes\nGants", facilitator_ids: [ ancien.id ])

    get "/api/v1/my/events/#{rec.id}/edit"
    assert_response :success
    e = response.parsed_body["event"]
    assert_equal true, e["projects"].first["academy"]
    assert_equal "8h30 au parking", e.dig("logistics", "meeting_point")
    assert_includes e.dig("logistics", "accommodation_info"), "Gîte des 4 Sources"
    assert_includes e.dig("logistics", "meals_info"), "Repas partagé"
    assert_includes e.dig("logistics", "day_program"), "9h accueil, 9h30 greffe"
    assert_equal "Bottes\nGants", e.dig("logistics", "packing_list")
    assert_equal [ ancien.id ], e.dig("logistics", "facilitator_ids")
    ids = e["facilitators"].map { |f| f["id"] }
    assert_includes ids, iris.id
    assert_includes ids, ancien.id
    assert_not_includes ids, passant.id
  end

  test "edit : un projet ordinaire n'est pas Academy, sa logistique est vide" do
    rec = Recording.compose!(bucket: @projet, creator: @moi, parent: @calendrier, title: "Taille",
                             recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 3, 9)))
    get "/api/v1/my/events/#{rec.id}/edit"
    e = response.parsed_body["event"]
    assert_equal [], e["projects"], "un événement ordinaire ne propose aucun projet"
    assert_equal [], e["facilitators"]
    assert_equal({ "meeting_point" => "", "day_program" => "", "accommodation_info" => "", "meals_info" => "", "packing_list" => "", "facilitator_ids" => [] }, e["logistics"])
  end

  test "écrire la logistique par la porte du composer : une entrée par ligne, les animateurs sont des contacts du hub et d'aucun autre" do
    iris = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    ailleurs = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Ailleurs", last_name: "Etranger")
    ecrire(:post, "/calendar/events", {
      target_project_id: activite_academy.id.to_s, organizers_in_participants: "1",
      schedule_entry: { title: "Jour 1", starts_at: "2026-11-12T09:00", ends_at: "2026-11-12T17:00", all_day: false, participant_ids: [],
                        meeting_point: "Gare", day_program: "<div>9h accueil</div>", accommodation_info: "<div>Gîte</div>", meals_info: "<div>Soupe</div>",
                        packing_list: "Bottes\nGants\n", facilitator_ids: [ iris.id ] }
    })
    assert_response :created
    entry = ScheduleEntry.order(:id).last
    assert_equal "Gare", entry.meeting_point
    assert_equal [ "Bottes", "Gants" ], entry.packing_list
    assert_equal [ iris.id ], entry.facilitator_ids
    assert_equal "Gîte", entry.accommodation_info.to_plain_text
    assert_equal "9h accueil", entry.day_program.to_plain_text

    ecrire(:patch, "/recordings/#{entry.recording.id}/schedule_entry", { recurring_scope: "this", schedule_entry: {
      title: "Jour 1", starts_at: "2026-11-12T09:00", ends_at: "2026-11-12T17:00", all_day: false, facilitator_ids: [ ailleurs.id ]
    } })
    assert_response :unprocessable_content
    assert_equal [ iris.id ], entry.reload.facilitator_ids, "un contact d'un autre hub n'anime rien ici"

    ecrire(:patch, "/recordings/#{entry.recording.id}/schedule_entry", { recurring_scope: "this", schedule_entry: {
      title: "Jour 1", starts_at: "2026-11-12T09:00", ends_at: "2026-11-12T17:00", all_day: false, facilitator_ids: [], packing_list: ""
    } })
    assert_response :success
    assert_empty entry.reload.facilitator_ids
    assert_empty entry.packing_list
    assert_equal "Gare", entry.meeting_point, "une clé absente ne vide rien"
  end

  # ── Écritures du composer : la portée sur une occurrence ───────────────────

  test "créer une série : la récurrence, les organisateurs et les participants passent" do
    creer_serie
    assert_equal "weekly", @serie.recurrence
    assert_equal [ @moi.id ], @serie.organizer_ids
    assert_equal [ @collegue.id, @moi.id ].sort, @serie.participant_ids.sort
    assert occurrence_du(Date.new(2026, 11, 25)), "les occurrences sont déroulées"
  end

  test "« cet événement » sur une occurrence : elle seule change, détachée, et sa date n'est pas reposée" do
    creer_serie
    jour = Date.new(2026, 11, 18)
    occ = occurrence_du(jour)
    ecrire(:patch, "/recordings/#{occ.recording.id}/schedule_entry",
           charge_du_composer(occ, scope: "this", title: "Point déplacé", debut: "14:00", fin: "15:00"))
    assert_response :success

    occ.reload
    assert occ.standalone?, "détachée de la série"
    assert_equal "Point déplacé", occ.recording.reload.title
    assert_includes @serie.reload.recurrence_exceptions, jour
    assert_equal TITRE, occurrence_du(Date.new(2026, 11, 25)).recording.title, "les autres ne bougent pas"

    ScheduleExpansionJob.perform_now
    assert_equal 1, actives_du(jour).count, "une seule réunion le 18 novembre"
  end

  # Ce que le composer ENVOIE depuis une occurrence (Events.tsx, `champsPourLaSerie`) :
  # pour « et les suivants » et « toute la série », les dates de la RÈGLE lues
  # dans `GET edit` (series_starts, series_ends), décalées de ce que la personne
  # a changé ; les participants de l'occurrence ; les organisateurs seulement
  # s'il y en a. `jours` décale le jour, `debut` et `fin` posent l'heure.
  def charge_du_composer(occ, scope:, title: TITRE, jours: 0, debut: nil, fin: nil)
    get "/api/v1/my/events/#{occ.recording.id}/edit"
    assert_response :success
    e = response.parsed_body["event"]
    base = scope == "this" ? e["starts"]["date"] : e["series_starts"]["date"]
    base_fin = scope == "this" ? e["ends"]["date"] : e["series_ends"]["date"]
    jour = (Date.iso8601(base) + jours).iso8601
    jour_fin = (Date.iso8601(base_fin) + jours).iso8601
    {
      recurring_scope: scope,
      schedule_entry: {
        title: title,
        starts_at: "#{jour}T#{debut || e["starts"]["time"]}",
        ends_at: "#{jour_fin}T#{fin || e["ends"]["time"]}",
        all_day: e["all_day"], meeting_mode: e["meeting_mode"],
        participant_ids: e["participant_ids"],
        **(e["organizer_ids"].any? ? { organizer_ids: e["organizer_ids"] } : {})
      }
    }
  end

  def titres_actifs_du(jour) = actives_du(jour).map { _1.recording.title }

  test "edit : les dates de la RÈGLE à côté de celles de l'occurrence" do
    creer_serie
    get "/api/v1/my/events/#{occurrence_du(Date.new(2026, 11, 18)).recording.id}/edit"
    e = response.parsed_body["event"]
    assert_equal({ "date" => "2026-11-04", "time" => "09:00" }, e["series_starts"])
    assert_equal({ "date" => "2026-11-04", "time" => "10:30" }, e["series_ends"])
  end

  test "« toute la série » depuis une occurrence, titre seul : la règle ne bouge pas, les dates d'avant restent, le titre suit" do
    creer_serie
    occ = occurrence_du(Date.new(2026, 11, 18))
    ecrire(:patch, "/recordings/#{occ.recording.id}/schedule_entry", charge_du_composer(occ, scope: "all", title: "Point renommé"))
    assert_response :success

    @serie.reload
    assert_equal Time.zone.local(2026, 11, 4, 9, 0), @serie.starts_at
    assert_equal Time.zone.local(2026, 11, 4, 10, 30), @serie.ends_at
    [ 4, 11, 18, 25 ].each do |j|
      assert_equal [ "Point renommé" ], titres_actifs_du(Date.new(2026, 11, j)), "le #{j} novembre"
    end
    assert_equal 9, actives_du(Date.new(2026, 11, 4)).sole.starts_at.hour
  end

  test "« et les suivants » depuis une occurrence, nouvelle heure : les dates d'avant restent à 9 h, l'avenir passe à 10 h" do
    creer_serie
    occ = occurrence_du(Date.new(2026, 11, 18))
    ecrire(:patch, "/recordings/#{occ.recording.id}/schedule_entry",
           charge_du_composer(occ, scope: "following", title: "Point renommé", debut: "10:00", fin: "11:30"))
    assert_response :success

    assert_equal Date.new(2026, 11, 4), @serie.reload.starts_at.to_date, "la règle garde son premier jour"
    assert_equal "Point renommé", @serie.recording.reload.title
    [ 4, 11 ].each do |j|
      jour = actives_du(Date.new(2026, 11, j)).sole
      assert_equal 9, jour.starts_at.hour, "le #{j} novembre reste à 9 h"
    end
    [ 18, 25 ].each do |j|
      jour = actives_du(Date.new(2026, 11, j)).sole
      assert_equal [ 10, 0 ], [ jour.starts_at.hour, jour.starts_at.min ], "le #{j} novembre"
      assert_equal 11, jour.ends_at.hour
      assert_equal "Point renommé", jour.recording.title
    end
  end

  test "« toute la série » depuis une occurrence, un jour plus tard : toute la série passe au jeudi, sans reste le mercredi" do
    creer_serie
    occ = occurrence_du(Date.new(2026, 11, 18))
    ecrire(:patch, "/recordings/#{occ.recording.id}/schedule_entry", charge_du_composer(occ, scope: "all", jours: 1))
    assert_response :success

    assert_equal Time.zone.local(2026, 11, 5, 9, 0), @serie.reload.starts_at
    [ 4, 11, 18, 25 ].each { |j| assert_equal 0, actives_du(Date.new(2026, 11, j)).count, "plus rien le mercredi #{j}" }
    [ 5, 12, 19, 26 ].each { |j| assert_equal 1, actives_du(Date.new(2026, 11, j)).count, "le jeudi #{j}" }
  end

  test "« toute la série » depuis une occurrence : une date détachée garde sa place, les organisateurs restent" do
    creer_serie
    detachee = Date.new(2026, 12, 2)
    occurrence_du(detachee).detach_from_series!
    occ = occurrence_du(Date.new(2026, 11, 18))
    ecrire(:patch, "/recordings/#{occ.recording.id}/schedule_entry", charge_du_composer(occ, scope: "all", debut: "08:00", fin: "09:00"))
    assert_response :success

    assert_equal 8, @serie.reload.starts_at.hour
    assert_equal Date.new(2026, 11, 4), @serie.starts_at.to_date
    assert_equal [ @moi.id ], @serie.organizer_ids, "sans la clé, les organisateurs de la série restent"
    assert_equal 8, actives_du(Date.new(2026, 11, 25)).sole.starts_at.hour
    assert_equal 8, actives_du(Date.new(2026, 11, 4)).sole.starts_at.hour
    assert_equal 1, actives_du(detachee).count, "la date détachée n'est pas reposée"
  end

  test "supprimer « cet événement » d'une occurrence, puis la purger : la date reste vide" do
    creer_serie
    jour = Date.new(2026, 12, 9)
    occ = occurrence_du(jour)
    ecrire(:delete, "/recordings/#{occ.recording.id}/schedule_entry?recurring_scope=this")
    assert_response :no_content
    assert_equal 0, actives_du(jour).count

    travel_to Time.zone.local(2026, 11, 26, 4, 0)
    TrashPurgeJob.perform_now
    travel_to Time.zone.local(2026, 11, 26, 5, 40)
    ScheduleExpansionJob.perform_now
    assert_equal 0, actives_du(jour).count, "la date purgée n'est pas reposée"
  end

  test "supprimer « celui-ci et les suivants » d'une occurrence : la série s'arrête la veille" do
    creer_serie
    occ = occurrence_du(Date.new(2026, 11, 18))
    ecrire(:delete, "/recordings/#{occ.recording.id}/schedule_entry?recurring_scope=following")
    assert_response :no_content

    assert_equal Date.new(2026, 11, 17), @serie.reload.recurrence_until
    assert_equal 0, actives_du(Date.new(2026, 11, 18)).count
    assert_equal 0, actives_du(Date.new(2026, 11, 25)).count
    assert_equal 1, actives_du(Date.new(2026, 11, 11)).count
  end

  # ── Calendrier unique (2026-12-15) : le pôle de l'événement ────────────────

  test "le pôle choisi au composer colore l'événement dans l'agenda, et ses occurrences le portent" do
    pole = @hub.poles.create!(label: "Jardin des exemples", enabled: true)
    ecrire(:post, "/calendar/events", {
      target_project_id: "hub",
      schedule_entry: { title: "Les midis", starts_at: "2026-11-04T12:00", ends_at: "2026-11-04T13:00", recurrence: "weekly",
                        pole_id: pole.id.to_s, participant_ids: [] }
    })
    assert_response :created
    regle = ScheduleEntry.find_by!(recurrence_role: "series")
    assert_equal pole.id, regle.pole_id
    assert regle.series_instances.any?
    assert(regle.series_instances.all? { |i| i.pole_id == pole.id })

    get "/api/v1/agenda", params: { debut: "2026-11-02", fin: "2026-11-08" }
    assert_response :success
    agenda = response.parsed_body["agenda"]
    evenement = agenda["evenements"].find { |e| e["title"] == "Les midis" }
    cle = "pole-#{pole.id}"
    assert_equal cle, evenement["pole"]
    assert_includes agenda["poles"].map { |p| p["key"] }, cle
  end

  test "changer le pôle de toute la série le change sur chaque occurrence ; vide = Transversal" do
    creer_serie
    pole = @hub.poles.create!(label: "Jardin des exemples", enabled: true)
    occ = occurrence_du(Date.new(2026, 11, 18))
    charge = charge_du_composer(occ, scope: "all")
    charge[:schedule_entry][:pole_id] = pole.id.to_s
    ecrire(:patch, "/recordings/#{occ.recording.id}/schedule_entry", charge)
    assert_response :success
    assert_equal pole.id, @serie.reload.pole_id
    assert(@serie.series_instances.reload.all? { |i| i.pole_id == pole.id })

    # Les occurrences futures ont été reposées : on repart de la nouvelle.
    occ = occurrence_du(Date.new(2026, 11, 25))
    charge = charge_du_composer(occ, scope: "all")
    charge[:schedule_entry][:pole_id] = ""
    ecrire(:patch, "/recordings/#{occ.recording.id}/schedule_entry", charge)
    assert_response :success
    assert_nil @serie.reload.pole_id
  end

  test "un pôle d'un autre hub ou éteint n'est jamais posé" do
    eteint = @hub.poles.create!(label: "Éteint", enabled: false)
    ailleurs = hubs(:catalunya).poles.create!(label: "Allà", enabled: true)
    [ eteint, ailleurs ].each do |pole|
      assert_no_difference -> { ScheduleEntry.where(pole_id: pole.id).count } do
        ecrire(:post, "/calendar/events", { target_project_id: "hub",
                                            schedule_entry: { title: "X", starts_at: "2026-11-04T12:00", pole_id: pole.id.to_s, participant_ids: [] } })
      end
      assert_response :not_found
    end
  end
end
