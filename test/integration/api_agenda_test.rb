require "test_helper"

# v2, l'Agenda de la couche perso (GET /api/v1/agenda). Ce que ce banc gèle :
# - les événements de la période, tous mes hubs, avec leur hub et leur pôle ;
# - « Mon agenda » = je participe OU j'organise ;
# - un événement annulé reste là, marqué ;
# - les occurrences d'une série, jamais sa règle ;
# - une séance de vitrine Academy passe, sans porte vers la session (lien du site) ;
# - rien d'un hub dont je ne suis pas membre ;
# - les congés scolaires et les anniversaires du hub ;
# - la période est bornée (62 jours) et une période à l'envers est refusée ;
# - les filtres du calendrier v1 (tâches datées, personne, recherche, projets,
#   favoris), « À venir », l'événement en cours et le flux iCal de chaque hub
#   (voir le bloc « Parité du calendrier v1 » en bas).
class ApiAgendaTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @projet.project_memberships.create!(user: @me)
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    @monday = Date.current.beginning_of_week(:monday)
    sign_in_as @me
  end

  def read(params = {})
    get "/api/v1/agenda", params: { start: @monday.iso8601, end: (@monday + 6).iso8601 }.merge(params)
    assert_response :success
    JSON.parse(response.body)["agenda"]
  end

  def evenement(title, jour: @monday + 2, participant: nil, organisateur: nil, projet: @projet, parent: @agenda, **attrs)
    entry = ScheduleEntry.new(starts_at: jour.in_time_zone.change(hour: 10), ends_at: jour.in_time_zone.change(hour: 12), **attrs)
    r = Recording.compose!(bucket: projet, creator: @me, parent: parent, title: title, recordable: entry)
    entry.schedule_entry_participants.create!(user: participant) if participant
    entry.organizers << organisateur if organisateur
    r
  end

  test "les événements de la semaine, avec hub, pôle, lieu, et rien d'avant ou d'après" do
    evenement("Taille des fruitiers", location: "Les 4 Sources")
    evenement("Trop tôt", jour: @monday - 3)
    evenement("Trop tard", jour: @monday + 9)

    body = read
    assert_equal [ "Taille des fruitiers" ], body["evenements"].map { _1["title"] }
    e = body["evenements"].first
    assert_equal @hub.id, e["hub_id"]
    assert_equal "Les 4 Sources", e["location"]
    assert_equal "Verger", e["project"]
    assert e["openable"]
    assert e["can_write"], "un membre du projet déplace l'événement"
    assert_equal [ "transversal" ], body["poles"].map { _1["key"] }
    assert_equal e["pole"], body["poles"].first["key"]
  end

  test "people_count : organisateurs et participants sans doublon (le « +N » des avatars, #381)" do
    r = evenement("Chantier collectif")
    entry = r.recordable
    people = (1..6).map { |i| User.create!(email_address: "personne#{i}@exemple.org", password: "secret-123456", first_name: "P#{i}", last_name: "Exemple") }
    entry.organizers << people[0] << people[1]
    # Cinq participants, dont l'un est aussi organisateur.
    [ people[1], people[2], people[3], people[4], people[5] ].each { entry.schedule_entry_participants.create!(user: _1) }

    e = read["evenements"].find { _1["title"] == "Chantier collectif" }
    assert_equal 2, e["organizers"].size
    assert_equal 5, e["participants"]
    assert_equal 6, e["people_count"]
    # Les visages de la vignette : organisateurs d'abord, sans doublon.
    assert_equal people.map(&:display_name), e["people"]
  end

  test "people : un événement sans organisateur montre ses participants" do
    r = evenement("Chantier collectif")
    people = (1..2).map { |i| User.create!(email_address: "venue#{i}@exemple.org", password: "secret-123456", first_name: "V#{i}", last_name: "Exemple") }
    people.each { r.recordable.schedule_entry_participants.create!(user: _1) }

    e = read["evenements"].find { _1["title"] == "Chantier collectif" }
    assert_empty e["organizers"]
    assert_equal people.map(&:display_name), e["people"]
  end

  test "pôles : clé canonique partagée, pôle propre au hub avec sa pastille, sinon Transversal" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    own = @hub.poles.create!(label: "Jardin des 4 Sources", enabled: true)
    @projet.update!(pole: academy)
    evenement("Atelier greffe")
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @me, pole: own)
    other.project_memberships.create!(user: @me)
    agenda = other.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    evenement("Semis", projet: other, parent: agenda)

    body = read
    assert_equal [ "academy", "pole-#{own.id}" ], body["poles"].map { _1["key"] }
    assert_equal "Jardin des 4 Sources", body["poles"].last["label"]
  end

  test "mon agenda : je participe ou j'organise, pas les autres" do
    evenement("J'y vais", participant: @me)
    evenement("J'organise", organisateur: @me)
    evenement("Pas moi", participant: @other_one)

    assert_equal 3, read["evenements"].size
    me = read(scope: "moi")["evenements"]
    assert_equal [ "J'organise", "J'y vais" ].sort, me.map { _1["title"] }.sort
    assert me.find { _1["title"] == "J'y vais" }["mine"]
    assert me.find { _1["title"] == "J'organise" }["organizes"]
  end

  test "les occurrences d'une série, jamais sa règle" do
    rule = evenement("Les midis (règle)")
    rule.recordable.update_columns(recurrence_role: "series")
    evenement("Les midis", recurrence_role: "instance")
    assert_equal [ "Les midis" ], read["evenements"].map { _1["title"] }
  end

  test "un événement annulé reste visible, marqué annulé" do
    r = evenement("Chantier annulé")
    r.recordable.update!(cancelled_at: Time.current)
    e = read["evenements"].find { _1["id"] == r.id }
    assert e["cancelled"]
  end

  test "une séance de vitrine Academy passe, sans porte vers la session" do
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, ouvre la coordination
    type = @hub.training_types.create!(name: "Taille", website_url: "https://exemple.org/taille")
    session = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", academy_status: "planned", registration_mode: "closed",
                              creator: @other_one, access: "invite_only", training_type: type)
    session.project_memberships.create!(user: @other_one)
    calendar = Current.set(user: @other_one, hub: @hub) { session.install_tool!(kind: "schedule", name: "Calendrier", creator: @other_one).root_recording }
    r = Current.set(user: @other_one, hub: @hub) { evenement("Séance 1", projet: session, parent: calendar) }

    e = read["evenements"].find { _1["id"] == r.id }
    assert e, "la séance de vitrine doit passer dans l'agenda"
    assert_not e["openable"]
    assert_not e["can_write"], "une séance de vitrine se lit, elle ne se déplace pas"
    assert_equal "https://exemple.org/taille", e["website_url"]
  end

  test "une adresse ancienne hors http(s) sur l'activité ne sort pas comme lien de la séance" do
    memberships(:one_wallonie).update_column(:role, "member")
    type = @hub.training_types.create!(name: "Taille", website_url: "https://exemple.org/taille")
    TrainingType.where(id: type.id).update_all([ "website_url = ?", "javascript:alert(1)" ])
    session = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", academy_status: "planned", registration_mode: "closed",
                              creator: @other_one, access: "invite_only", training_type: type)
    session.project_memberships.create!(user: @other_one)
    calendar = Current.set(user: @other_one, hub: @hub) { session.install_tool!(kind: "schedule", name: "Calendrier", creator: @other_one).root_recording }
    r = Current.set(user: @other_one, hub: @hub) { evenement("Séance 1", projet: session, parent: calendar) }

    e = read["evenements"].find { _1["id"] == r.id }
    assert_nil e["website_url"]
  end

  test "rien d'un hub dont je ne suis pas membre" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    Current.set(user: @other_one, hub: elsewhere) do
      project = Project.create!(hub: elsewhere, name: "Ailleurs", kind: "circle", creator: @other_one, access: "all_access")
      project.project_memberships.create!(user: @other_one)
      agenda = project.install_tool!(kind: "schedule", name: "Agenda", creator: @other_one).root_recording
      evenement("Pas pour moi", projet: project, parent: agenda, participant: @me)
    end
    elsewhere.training_holidays.create!(date: @monday + 1, label: "Vacances d'ailleurs")

    body = read
    assert_not_includes body["evenements"].map { _1["title"] }, "Pas pour moi"
    assert_not_includes body["conges"].map { _1["label"] }, "Vacances d'ailleurs"
    assert_not_includes body["hubs"].map { _1["id"] }, elsewhere.id

    year = read(end: (@monday + 365).iso8601, period: "annee", scope: "moi")
    assert_empty year["evenements"], "la vue Année suit la même règle"
    assert_equal 0, year["total"]
  end

  test "congés scolaires en plages, et anniversaires des membres" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: @monday, ends_on: @monday + 4, label: "Congé d'automne")
    day = @monday + 3
    @other_one.update!(birthday_day: day.day, birthday_month: day.month)

    body = read
    assert_equal [ { "hub_id" => @hub.id, "du" => @monday.iso8601, "au" => (@monday + 4).iso8601, "label" => "Congé d'automne" } ], body["conges"]
    assert_includes body["anniversaires"], { "date" => day.iso8601, "name" => @other_one.display_name }
  end

  test "la période est bornée, et une période à l'envers est refusée" do
    body = read(end: (@monday + 400).iso8601)
    assert_equal (@monday + 62).iso8601, body["fin"]

    get "/api/v1/agenda", params: { start: @monday.iso8601, end: (@monday - 1).iso8601 }
    assert_response :unprocessable_entity
    get "/api/v1/agenda", params: { start: "300000-01-01" }
    assert_response :unprocessable_entity
    get "/api/v1/agenda", params: { start: "pas-une-date" }
    assert_response :unprocessable_entity
  end

  test "la vue Année : une année d'un coup, événements seuls, sans les occurrences d'une série ni retenir le choix" do
    @me.remember_view_preference!("general", "tasks")
    evenement("Semisto Fest", jour: @monday + 200)
    evenement("Les midis", jour: @monday + 2, recurrence_role: "instance")
    evenement("Trop loin", jour: @monday + 400)

    body = read(end: (@monday + 400).iso8601, period: "annee", show: "events_tasks")
    assert_equal (@monday + 365).iso8601, body["fin"]
    assert body["annee"]
    assert_equal "events", body["show"]
    assert_equal [ "Semisto Fest" ], body["evenements"].map { _1["title"] }
    assert_empty body["taches"]
    assert_equal "tasks", @me.reload.view_preference("general"), "l'année n'écrase pas le choix Événements / Tâches"
  end

  test "la vue Année garde les séries annuelles et trimestrielles, écarte les fréquentes, et total suit la même règle" do
    { "Semisto Fest" => [ "yearly", {} ], "Semisto Day" => [ "monthly_custom", { "interval" => 3 } ],
      "Point mensuel" => [ "monthly_custom", { "interval" => 1 } ], "Cercle" => [ "monthly", {} ],
      "Les midis" => [ "weekly", {} ] }.each do |title, (rule, config)|
      series = evenement(title, recurrence: rule, recurrence_config: config, recurrence_role: "series").recordable
      evenement(title, jour: @monday + 30, recurrence_role: "instance", series_id: series.id)
    end
    evenement("Salon")

    year = { end: (@monday + 365).iso8601, period: "annee" }
    assert_equal [ "Salon", "Semisto Day", "Semisto Fest" ], read(year)["evenements"].map { _1["title"] }.sort
    filter = read(year.merge(q: "Salon"))
    assert_equal [ "Salon" ], filter["evenements"].map { _1["title"] }
    assert_equal 3, filter["total"], "les réunions que l'année ne montre jamais ne comptent pas comme masquées"
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/agenda"
    assert_response :unauthorized
  end

  # ── Parité du calendrier v1 : tâches, personne, recherche, projets, « À venir », en cours, flux ──

  def tache(title, jour: @monday + 1, assignes: [], projet: @projet, termine: false, createur: @me)
    list = Recording.compose!(bucket: projet, creator: createur, parent: projet.tools.find_by(kind: "todoset")&.root_recording || projet.install_tool!(kind: "todoset", name: "To-dos", creator: createur).root_recording,
                               recordable: Todolist.new, title: "Liste #{title}")
    r = Recording.compose!(bucket: projet, creator: createur, parent: list, recordable: Todo.new(due_on: jour, completed: termine), title: title)
    assignes.each { |u| r.recordable.assignees << u }
    r
  end

  test "la couche des tâches datées : présentes par défaut avec les événements, ou seules" do
    evenement("Réunion")
    t = tache("Commander les greffons")
    tache("Déjà fait", termine: true)
    tache("Trop tard", jour: @monday + 20)

    body = read
    assert_equal "events_tasks", body["show"]
    assert_equal [ "Réunion" ], body["evenements"].map { _1["title"] }
    assert_equal [ "Commander les greffons" ], body["taches"].map { _1["title"] }
    assert_equal t.id, body["taches"].first["id"]
    assert_equal (@monday + 1).iso8601, body["taches"].first["due_on"]
    assert_equal @hub.id, body["taches"].first["hub_id"]

    assert_empty read(show: "events")["taches"]

    only = read(show: "tasks")
    assert_empty only["evenements"]
    assert_equal 1, only["taches"].size
    assert_equal "tasks", only["show"]
  end

  test "le choix Événements / Tâches se retient par personne, comme sur l'écran v1" do
    assert_equal "events_tasks", read["show"]
    read(show: "tasks")
    assert_equal "tasks", @me.reload.view_preference("general")
    assert_equal "tasks", read["show"]
    assert_equal "tasks", read(show: "n'importe quoi")["show"] # une valeur inconnue ne s'impose pas : la préférence reste
  end

  test "les tâches ne s'élargissent pas : un projet où je n'ai pas de rôle, ou rangé, n'y entre pas" do
    memberships(:one_wallonie).update_column(:role, "member")
    private = Project.create!(hub: @hub, name: "Chez les autres", kind: "circle", creator: @other_one, access: "invite_only")
    private.project_memberships.create!(user: @other_one)
    Current.set(user: @other_one, hub: @hub) { tache("Pas la mienne", projet: private, createur: @other_one) }
    ranges = Project.create!(hub: @hub, name: "Rangé", kind: "circle", creator: @me)
    ranges.project_memberships.create!(user: @me)
    tache("Dans un projet rangé", projet: ranges)
    ranges.archive!
    tache("La mienne")

    titles = read(show: "tasks")["taches"].map { _1["title"] }
    assert_equal [ "La mienne" ], titles
  end

  test "le filtre par personne : ses événements (participante ou organisatrice) et ses tâches, et il remplace « moi »" do
    evenement("Chez Louis", participant: @other_one)
    evenement("Louis organise", organisateur: @other_one)
    evenement("Chez moi", participant: @me)
    tache("Tâche de Louis", assignes: [ @other_one ])
    tache("Tâche de moi", assignes: [ @me ])

    body = read(person_id: @other_one.id, show: "events_tasks", scope: "moi")
    assert_equal [ "Chez Louis", "Louis organise" ], body["evenements"].map { _1["title"] }.sort
    assert_equal [ "Tâche de Louis" ], body["taches"].map { _1["title"] }
    assert_equal "all", body["scope"]
    assert_equal @other_one.id, body["personne_id"]
  end

  test "une personne d'un autre hub, ou inconnue, ne filtre rien (jamais un filtre qui ment)" do
    foreign = User.create!(email_address: "etranger@exemple.org", password: "secret-123456", first_name: "E", last_name: "T")
    elsewhere = hubs(:catalunya)
    elsewhere.memberships.create!(user: foreign, role: "member") unless elsewhere.memberships.exists?(user: foreign)
    memberships(:one_catalunya).delete
    evenement("Visible", participant: @other_one)

    [ foreign.id, 0, "abc" ].each do |id|
      body = read(person_id: id)
      assert_nil body["personne_id"]
      assert_equal [ "Visible" ], body["evenements"].map { _1["title"] }
    end
  end

  test "le filtre texte lit le titre, sans traiter % ni _ comme des jokers" do
    evenement("Taille des fruitiers")
    evenement("Semis")
    assert_equal [ "Taille des fruitiers" ], read(q: "FRUIT")["evenements"].map { _1["title"] }
    assert_empty read(q: "%")["evenements"]
    assert_empty read(q: "_")["evenements"]
  end

  test "projets et favoris : seulement des projets que je lis, et le total dit ce que la vue cache" do
    evenement("Du verger")
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @me)
    other.project_memberships.create!(user: @me, starred: true)
    agenda = other.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    evenement("Du potager", projet: other, parent: agenda)

    assert_equal [ "Du potager" ], read(project_ids: [ other.id ])["evenements"].map { _1["title"] }
    assert_equal [ "Du potager" ], read(starred: "1")["evenements"].map { _1["title"] }
    body = read(project_ids: [ other.id ])
    assert_equal 2, body["total"]
    assert_equal 2, read["total"]

    # Un projet d'un hub que je ne vois pas : ignoré, la vue reste vide plutôt que d'y toucher.
    memberships(:one_catalunya).delete
    elsewhere = hubs(:catalunya)
    foreign_project = Project.create!(hub: elsewhere, name: "Chez eux", kind: "circle", creator: @other_one, access: "all_access")
    body = read(project_ids: [ foreign_project.id ])
    assert_empty body["evenements"]
    assert_not_includes body["evenements"].map { _1["project_id"] }, foreign_project.id
  end

  test "les choix des filtres : les gens de mes hubs et les projets que je lis, rien d'un autre hub" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    foreign = Project.create!(hub: elsewhere, name: "Chez eux", kind: "circle", creator: @other_one, access: "all_access")
    Current.set(user: @other_one, hub: elsewhere) { foreign.install_tool!(kind: "schedule", name: "Agenda", creator: @other_one) }
    @projet.project_memberships.find_by(user: @me).update!(starred: true)

    get "/api/v1/agenda/filters"
    assert_response :success
    filters = JSON.parse(response.body)["filtres"]
    assert_includes filters["personnes"].map { _1["id"] }, @other_one.id
    orchard = filters["projets"].find { _1["id"] == @projet.id }
    assert orchard["favori"]
    assert_equal @hub.id, orchard["hub_id"]
    assert_not_includes filters["projets"].map { _1["id"] }, foreign.id
  end

  test "« À venir » : à partir d'aujourd'hui, les trois groupes, sans les annulés, sous les mêmes filtres" do
    today = Date.current
    week_end = today.end_of_week(:monday)
    evenement("Cette semaine", jour: today, participant: @me)
    evenement("La suivante", jour: week_end + 2)
    evenement("Plus tard", jour: week_end + 20)
    cancelled = evenement("Annulé", jour: today)
    cancelled.recordable.update!(cancelled_at: Time.current)
    evenement("Hier", jour: today - 1)

    body = read
    av = body["a_venir"]
    assert_equal [ "Cette semaine" ], av["cette_semaine"].map { _1["title"] }
    assert_equal [ "La suivante" ], av["semaine_prochaine"].map { _1["title"] }
    assert_equal [ "Plus tard" ], av["plus_tard"].map { _1["title"] }
    assert_equal today.iso8601, av["cette_semaine"].first["jour"]

    # Il obéit aux filtres de l'écran, et ne dépend pas de la période affichée.
    me = read(scope: "moi", start: (@monday + 30).iso8601, end: (@monday + 36).iso8601)
    assert_equal [ "Cette semaine" ], me["a_venir"].values.flatten.map { _1["title"] }
    assert_empty read(show: "tasks")["a_venir"].values.flatten
  end

  test "« Plus tard » n'en garde que quatre" do
    week_end = Date.current.end_of_week(:monday)
    6.times { |i| evenement("Loin #{i}", jour: week_end + 15 + i) }
    assert_equal 4, read["a_venir"]["plus_tard"].size
  end

  test "l'événement en cours ressort ; un événement fini ou annulé non" do
    now = Time.current
    in_progress = evenement("En ce moment")
    in_progress.recordable.update_columns(starts_at: now - 30.minutes, ends_at: now + 30.minutes)
    finished = evenement("Fini")
    finished.recordable.update_columns(starts_at: now - 3.hours, ends_at: now - 2.hours)
    body = get_current_week
    assert body.find { _1["title"] == "En ce moment" }["en_cours"]
    assert_not body.find { _1["title"] == "En ce moment" }["reunion_en_cours"]
    assert_not body.find { _1["title"] == "Fini" }["en_cours"]
  end

  test "une réunion démarrée est « réunion en cours », même toute la journée et avant sa fenêtre" do
    now = Time.current
    started = evenement("Réunion démarrée", jour: @monday + 3, all_day: true, meeting_mode: true)
    started.recordable.update_columns(meeting_started_at: now)
    close = evenement("Réunion close", jour: @monday + 3, all_day: true, meeting_mode: true)
    close.recordable.update_columns(meeting_started_at: now - 2.hours, meeting_ended_at: now - 1.hour)

    body = read["evenements"]
    live = body.find { _1["title"] == "Réunion démarrée" }
    assert live["reunion_en_cours"]
    assert_not live["en_cours"]
    assert_not body.find { _1["title"] == "Réunion close" }["reunion_en_cours"]
  end

  def get_current_week
    get "/api/v1/agenda", params: { start: (Date.current - 1).iso8601, end: (Date.current + 1).iso8601 }
    JSON.parse(response.body)["agenda"]["evenements"]
  end

  test "l'abonnement iCal de chaque hub suit les filtres, et le flux répond avec le jeton" do
    evenement("Dans le flux")
    body = read(q: "flux", project_ids: [ @projet.id ], show: "events_tasks")
    abo = body["abonnements"].find { _1["hub_id"] == @hub.id }
    assert abo
    uri = URI.parse(abo["url"])
    assert_equal "/calendar/feed", uri.path
    query = Rack::Utils.parse_nested_query(uri.query)
    assert_equal @hub.id.to_s, query["hub_id"]
    assert_equal "flux", query["q"]
    assert_equal "events_tasks", query["show"]
    assert_equal [ @projet.id.to_s ], query["project_ids"]
    assert_equal "everyone", query["scope"]

    delete session_path
    get abo["url"]
    assert_response :success
    assert_includes response.body, "Dans le flux"
  end

  test "l'abonnement « ce qui me concerne » le dit au flux, et un hub sans projet filtré n'a pas de lien" do
    body = read(scope: "moi")
    assert_equal "mine", Rack::Utils.parse_nested_query(URI.parse(body["abonnements"].first["url"]).query)["scope"]

    without = read(project_ids: [ 0 ])
    assert_empty without["abonnements"]
  end

  test "pas d'abonnement pour un hub dont la personne filtrée n'est pas membre" do
    # users(:two) n'est que dans Wallonie ; moi, dans Wallonie et Catalunya.
    assert_not Membership.exists?(user_id: @other_one.id, hub_id: hubs(:catalunya).id)

    body = read(person_id: @other_one.id)
    assert_equal @other_one.id, body["personne_id"]
    assert_equal [ @hub.id ], body["abonnements"].map { _1["hub_id"] }

    assert_includes read["abonnements"].map { _1["hub_id"] }, hubs(:catalunya).id
  end

  test "le jeton iCal permanent ne sort que pour la session de l'écran, jamais pour un jeton Bearer" do
    assert_not_empty read["abonnements"]

    token = ApiToken.create!(user: @me, hub: @hub, name: "cli")
    get "/api/v1/agenda", params: { start: @monday.iso8601, end: (@monday + 6).iso8601 }, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal [], JSON.parse(response.body)["agenda"]["abonnements"]
    assert_not_includes response.body, "calendar/feed"
  end

  test "les clés de pôle de chaque hub, pour y poser les pastilles allumées dans le flux" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    body = read
    poles = body["abonnements"].find { _1["hub_id"] == @hub.id }["poles"]
    assert_equal academy.id.to_s, poles["academy"]
    assert_equal "none", poles["transversal"]
  end

  test "sans projet, la pastille d'un pôle des projets que je lis reste, à zéro événement" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    @projet.update!(pole: academy)
    assert_equal [ "academy" ], read["poles"].map { _1["key"] }
    assert_empty read["evenements"]
  end
end
