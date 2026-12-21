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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    @lundi = Date.current.beginning_of_week(:monday)
    sign_in_as @moi
  end

  def lire(params = {})
    get "/api/v1/agenda", params: { debut: @lundi.iso8601, fin: (@lundi + 6).iso8601 }.merge(params)
    assert_response :success
    JSON.parse(response.body)["agenda"]
  end

  def evenement(titre, jour: @lundi + 2, participant: nil, organisateur: nil, projet: @projet, parent: @agenda, **attrs)
    entry = ScheduleEntry.new(starts_at: jour.in_time_zone.change(hour: 10), ends_at: jour.in_time_zone.change(hour: 12), **attrs)
    r = Recording.compose!(bucket: projet, creator: @moi, parent: parent, title: titre, recordable: entry)
    entry.schedule_entry_participants.create!(user: participant) if participant
    entry.organizers << organisateur if organisateur
    r
  end

  test "les événements de la semaine, avec hub, pôle, lieu, et rien d'avant ou d'après" do
    evenement("Taille des fruitiers", location: "Les 4 Sources")
    evenement("Trop tôt", jour: @lundi - 3)
    evenement("Trop tard", jour: @lundi + 9)

    corps = lire
    assert_equal [ "Taille des fruitiers" ], corps["evenements"].map { _1["title"] }
    e = corps["evenements"].first
    assert_equal @hub.id, e["hub_id"]
    assert_equal "Les 4 Sources", e["location"]
    assert_equal "Verger", e["project"]
    assert e["openable"]
    assert e["can_write"], "un membre du projet déplace l'événement"
    assert_equal [ "transversal" ], corps["poles"].map { _1["key"] }
    assert_equal e["pole"], corps["poles"].first["key"]
  end

  test "people_count : organisateurs et participants sans doublon (le « +N » des avatars, #381)" do
    r = evenement("Chantier collectif")
    entry = r.recordable
    gens = (1..6).map { |i| User.create!(email_address: "personne#{i}@exemple.org", password: "secret-123456", first_name: "P#{i}", last_name: "Exemple") }
    entry.organizers << gens[0] << gens[1]
    # Cinq participants, dont l'un est aussi organisateur.
    [ gens[1], gens[2], gens[3], gens[4], gens[5] ].each { entry.schedule_entry_participants.create!(user: _1) }

    e = lire["evenements"].find { _1["title"] == "Chantier collectif" }
    assert_equal 2, e["organizers"].size
    assert_equal 5, e["participants"]
    assert_equal 6, e["people_count"]
    # Les visages de la vignette : organisateurs d'abord, sans doublon.
    assert_equal gens.map(&:display_name), e["people"]
  end

  test "people : un événement sans organisateur montre ses participants" do
    r = evenement("Chantier collectif")
    gens = (1..2).map { |i| User.create!(email_address: "venue#{i}@exemple.org", password: "secret-123456", first_name: "V#{i}", last_name: "Exemple") }
    gens.each { r.recordable.schedule_entry_participants.create!(user: _1) }

    e = lire["evenements"].find { _1["title"] == "Chantier collectif" }
    assert_empty e["organizers"]
    assert_equal gens.map(&:display_name), e["people"]
  end

  test "pôles : clé canonique partagée, pôle propre au hub avec sa pastille, sinon Transversal" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    propre = @hub.poles.create!(label: "Jardin des 4 Sources", enabled: true)
    @projet.update!(pole: academy)
    evenement("Atelier greffe")
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @moi, pole: propre)
    autre.project_memberships.create!(user: @moi)
    agenda = autre.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    evenement("Semis", projet: autre, parent: agenda)

    corps = lire
    assert_equal [ "academy", "pole-#{propre.id}" ], corps["poles"].map { _1["key"] }
    assert_equal "Jardin des 4 Sources", corps["poles"].last["label"]
  end

  test "mon agenda : je participe ou j'organise, pas les autres" do
    evenement("J'y vais", participant: @moi)
    evenement("J'organise", organisateur: @moi)
    evenement("Pas moi", participant: @autre)

    assert_equal 3, lire["evenements"].size
    moi = lire(scope: "moi")["evenements"]
    assert_equal [ "J'organise", "J'y vais" ].sort, moi.map { _1["title"] }.sort
    assert moi.find { _1["title"] == "J'y vais" }["mine"]
    assert moi.find { _1["title"] == "J'organise" }["organizes"]
  end

  test "les occurrences d'une série, jamais sa règle" do
    regle = evenement("Les midis (règle)")
    regle.recordable.update_columns(recurrence_role: "series")
    evenement("Les midis", recurrence_role: "instance")
    assert_equal [ "Les midis" ], lire["evenements"].map { _1["title"] }
  end

  test "un événement annulé reste visible, marqué annulé" do
    r = evenement("Chantier annulé")
    r.recordable.update!(cancelled_at: Time.current)
    e = lire["evenements"].find { _1["id"] == r.id }
    assert e["cancelled"]
  end

  test "une séance de vitrine Academy passe, sans porte vers la session" do
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, ouvre la coordination
    type = @hub.training_types.create!(name: "Taille", website_url: "https://exemple.org/taille")
    session = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", academy_status: "planned", registration_mode: "closed",
                              creator: @autre, access: "invite_only", training_type: type)
    session.project_memberships.create!(user: @autre)
    calendrier = Current.set(user: @autre, hub: @hub) { session.install_tool!(kind: "schedule", name: "Calendrier", creator: @autre).root_recording }
    r = Current.set(user: @autre, hub: @hub) { evenement("Séance 1", projet: session, parent: calendrier) }

    e = lire["evenements"].find { _1["id"] == r.id }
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
                              creator: @autre, access: "invite_only", training_type: type)
    session.project_memberships.create!(user: @autre)
    calendrier = Current.set(user: @autre, hub: @hub) { session.install_tool!(kind: "schedule", name: "Calendrier", creator: @autre).root_recording }
    r = Current.set(user: @autre, hub: @hub) { evenement("Séance 1", projet: session, parent: calendrier) }

    e = lire["evenements"].find { _1["id"] == r.id }
    assert_nil e["website_url"]
  end

  test "rien d'un hub dont je ne suis pas membre" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    Current.set(user: @autre, hub: ailleurs) do
      projet = Project.create!(hub: ailleurs, name: "Ailleurs", kind: "circle", creator: @autre, access: "all_access")
      projet.project_memberships.create!(user: @autre)
      agenda = projet.install_tool!(kind: "schedule", name: "Agenda", creator: @autre).root_recording
      evenement("Pas pour moi", projet: projet, parent: agenda, participant: @moi)
    end
    ailleurs.training_holidays.create!(date: @lundi + 1, label: "Vacances d'ailleurs")

    corps = lire
    assert_not_includes corps["evenements"].map { _1["title"] }, "Pas pour moi"
    assert_not_includes corps["conges"].map { _1["label"] }, "Vacances d'ailleurs"
    assert_not_includes corps["hubs"].map { _1["id"] }, ailleurs.id

    annee = lire(fin: (@lundi + 365).iso8601, periode: "annee", scope: "moi")
    assert_empty annee["evenements"], "la vue Année suit la même règle"
    assert_equal 0, annee["total"]
  end

  test "congés scolaires en plages, et anniversaires des membres" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: @lundi, ends_on: @lundi + 4, label: "Congé d'automne")
    jour = @lundi + 3
    @autre.update!(birthday_day: jour.day, birthday_month: jour.month)

    corps = lire
    assert_equal [ { "hub_id" => @hub.id, "du" => @lundi.iso8601, "au" => (@lundi + 4).iso8601, "label" => "Congé d'automne" } ], corps["conges"]
    assert_includes corps["anniversaires"], { "date" => jour.iso8601, "name" => @autre.display_name }
  end

  test "la période est bornée, et une période à l'envers est refusée" do
    corps = lire(fin: (@lundi + 400).iso8601)
    assert_equal (@lundi + 62).iso8601, corps["fin"]

    get "/api/v1/agenda", params: { debut: @lundi.iso8601, fin: (@lundi - 1).iso8601 }
    assert_response :unprocessable_entity
    get "/api/v1/agenda", params: { debut: "300000-01-01" }
    assert_response :unprocessable_entity
    get "/api/v1/agenda", params: { debut: "pas-une-date" }
    assert_response :unprocessable_entity
  end

  test "la vue Année : une année d'un coup, événements seuls, sans les occurrences d'une série ni retenir le choix" do
    @moi.remember_view_preference!("general", "tasks")
    evenement("Semisto Fest", jour: @lundi + 200)
    evenement("Les midis", jour: @lundi + 2, recurrence_role: "instance")
    evenement("Trop loin", jour: @lundi + 400)

    corps = lire(fin: (@lundi + 400).iso8601, periode: "annee", show: "events_tasks")
    assert_equal (@lundi + 365).iso8601, corps["fin"]
    assert corps["annee"]
    assert_equal "events", corps["show"]
    assert_equal [ "Semisto Fest" ], corps["evenements"].map { _1["title"] }
    assert_empty corps["taches"]
    assert_equal "tasks", @moi.reload.view_preference("general"), "l'année n'écrase pas le choix Événements / Tâches"
  end

  test "la vue Année garde les séries annuelles et trimestrielles, écarte les fréquentes, et total suit la même règle" do
    { "Semisto Fest" => [ "yearly", {} ], "Semisto Day" => [ "monthly_custom", { "interval" => 3 } ],
      "Point mensuel" => [ "monthly_custom", { "interval" => 1 } ], "Cercle" => [ "monthly", {} ],
      "Les midis" => [ "weekly", {} ] }.each do |titre, (regle, config)|
      serie = evenement(titre, recurrence: regle, recurrence_config: config, recurrence_role: "series").recordable
      evenement(titre, jour: @lundi + 30, recurrence_role: "instance", series_id: serie.id)
    end
    evenement("Salon")

    annee = { fin: (@lundi + 365).iso8601, periode: "annee" }
    assert_equal [ "Salon", "Semisto Day", "Semisto Fest" ], lire(annee)["evenements"].map { _1["title"] }.sort
    filtre = lire(annee.merge(q: "Salon"))
    assert_equal [ "Salon" ], filtre["evenements"].map { _1["title"] }
    assert_equal 3, filtre["total"], "les réunions que l'année ne montre jamais ne comptent pas comme masquées"
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/agenda"
    assert_response :unauthorized
  end

  # ── Parité du calendrier v1 : tâches, personne, recherche, projets, « À venir », en cours, flux ──

  def tache(titre, jour: @lundi + 1, assignes: [], projet: @projet, termine: false, createur: @moi)
    liste = Recording.compose!(bucket: projet, creator: createur, parent: projet.tools.find_by(kind: "todoset")&.root_recording || projet.install_tool!(kind: "todoset", name: "To-dos", creator: createur).root_recording,
                               recordable: Todolist.new, title: "Liste #{titre}")
    r = Recording.compose!(bucket: projet, creator: createur, parent: liste, recordable: Todo.new(due_on: jour, completed: termine), title: titre)
    assignes.each { |u| r.recordable.assignees << u }
    r
  end

  test "la couche des tâches datées : présentes par défaut avec les événements, ou seules" do
    evenement("Réunion")
    t = tache("Commander les greffons")
    tache("Déjà fait", termine: true)
    tache("Trop tard", jour: @lundi + 20)

    corps = lire
    assert_equal "events_tasks", corps["show"]
    assert_equal [ "Réunion" ], corps["evenements"].map { _1["title"] }
    assert_equal [ "Commander les greffons" ], corps["taches"].map { _1["title"] }
    assert_equal t.id, corps["taches"].first["id"]
    assert_equal (@lundi + 1).iso8601, corps["taches"].first["due_on"]
    assert_equal @hub.id, corps["taches"].first["hub_id"]

    assert_empty lire(show: "events")["taches"]

    seules = lire(show: "tasks")
    assert_empty seules["evenements"]
    assert_equal 1, seules["taches"].size
    assert_equal "tasks", seules["show"]
  end

  test "le choix Événements / Tâches se retient par personne, comme sur l'écran v1" do
    assert_equal "events_tasks", lire["show"]
    lire(show: "tasks")
    assert_equal "tasks", @moi.reload.view_preference("general")
    assert_equal "tasks", lire["show"]
    assert_equal "tasks", lire(show: "n'importe quoi")["show"] # une valeur inconnue ne s'impose pas : la préférence reste
  end

  test "les tâches ne s'élargissent pas : un projet où je n'ai pas de rôle, ou rangé, n'y entre pas" do
    memberships(:one_wallonie).update_column(:role, "member")
    prive = Project.create!(hub: @hub, name: "Chez les autres", kind: "circle", creator: @autre, access: "invite_only")
    prive.project_memberships.create!(user: @autre)
    Current.set(user: @autre, hub: @hub) { tache("Pas la mienne", projet: prive, createur: @autre) }
    ranges = Project.create!(hub: @hub, name: "Rangé", kind: "circle", creator: @moi)
    ranges.project_memberships.create!(user: @moi)
    tache("Dans un projet rangé", projet: ranges)
    ranges.archive!
    tache("La mienne")

    titres = lire(show: "tasks")["taches"].map { _1["title"] }
    assert_equal [ "La mienne" ], titres
  end

  test "le filtre par personne : ses événements (participante ou organisatrice) et ses tâches, et il remplace « moi »" do
    evenement("Chez Louis", participant: @autre)
    evenement("Louis organise", organisateur: @autre)
    evenement("Chez moi", participant: @moi)
    tache("Tâche de Louis", assignes: [ @autre ])
    tache("Tâche de moi", assignes: [ @moi ])

    corps = lire(person_id: @autre.id, show: "events_tasks", scope: "moi")
    assert_equal [ "Chez Louis", "Louis organise" ], corps["evenements"].map { _1["title"] }.sort
    assert_equal [ "Tâche de Louis" ], corps["taches"].map { _1["title"] }
    assert_equal "tout", corps["scope"]
    assert_equal @autre.id, corps["personne_id"]
  end

  test "une personne d'un autre hub, ou inconnue, ne filtre rien (jamais un filtre qui ment)" do
    etranger = User.create!(email_address: "etranger@exemple.org", password: "secret-123456", first_name: "E", last_name: "T")
    ailleurs = hubs(:catalunya)
    ailleurs.memberships.create!(user: etranger, role: "member") unless ailleurs.memberships.exists?(user: etranger)
    memberships(:one_catalunya).delete
    evenement("Visible", participant: @autre)

    [ etranger.id, 0, "abc" ].each do |id|
      corps = lire(person_id: id)
      assert_nil corps["personne_id"]
      assert_equal [ "Visible" ], corps["evenements"].map { _1["title"] }
    end
  end

  test "le filtre texte lit le titre, sans traiter % ni _ comme des jokers" do
    evenement("Taille des fruitiers")
    evenement("Semis")
    assert_equal [ "Taille des fruitiers" ], lire(q: "FRUIT")["evenements"].map { _1["title"] }
    assert_empty lire(q: "%")["evenements"]
    assert_empty lire(q: "_")["evenements"]
  end

  test "projets et favoris : seulement des projets que je lis, et le total dit ce que la vue cache" do
    evenement("Du verger")
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @moi)
    autre.project_memberships.create!(user: @moi, starred: true)
    agenda = autre.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    evenement("Du potager", projet: autre, parent: agenda)

    assert_equal [ "Du potager" ], lire(project_ids: [ autre.id ])["evenements"].map { _1["title"] }
    assert_equal [ "Du potager" ], lire(starred: "1")["evenements"].map { _1["title"] }
    corps = lire(project_ids: [ autre.id ])
    assert_equal 2, corps["total"]
    assert_equal 2, lire["total"]

    # Un projet d'un hub que je ne vois pas : ignoré, la vue reste vide plutôt que d'y toucher.
    memberships(:one_catalunya).delete
    ailleurs = hubs(:catalunya)
    projet_etranger = Project.create!(hub: ailleurs, name: "Chez eux", kind: "circle", creator: @autre, access: "all_access")
    corps = lire(project_ids: [ projet_etranger.id ])
    assert_empty corps["evenements"]
    assert_not_includes corps["evenements"].map { _1["project_id"] }, projet_etranger.id
  end

  test "les choix des filtres : les gens de mes hubs et les projets que je lis, rien d'un autre hub" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    etranger = Project.create!(hub: ailleurs, name: "Chez eux", kind: "circle", creator: @autre, access: "all_access")
    Current.set(user: @autre, hub: ailleurs) { etranger.install_tool!(kind: "schedule", name: "Agenda", creator: @autre) }
    @projet.project_memberships.find_by(user: @moi).update!(starred: true)

    get "/api/v1/agenda/filtres"
    assert_response :success
    filtres = JSON.parse(response.body)["filtres"]
    assert_includes filtres["personnes"].map { _1["id"] }, @autre.id
    verger = filtres["projets"].find { _1["id"] == @projet.id }
    assert verger["favori"]
    assert_equal @hub.id, verger["hub_id"]
    assert_not_includes filtres["projets"].map { _1["id"] }, etranger.id
  end

  test "« À venir » : à partir d'aujourd'hui, les trois groupes, sans les annulés, sous les mêmes filtres" do
    aujourdhui = Date.current
    fin_semaine = aujourdhui.end_of_week(:monday)
    evenement("Cette semaine", jour: aujourdhui, participant: @moi)
    evenement("La suivante", jour: fin_semaine + 2)
    evenement("Plus tard", jour: fin_semaine + 20)
    annule = evenement("Annulé", jour: aujourdhui)
    annule.recordable.update!(cancelled_at: Time.current)
    evenement("Hier", jour: aujourdhui - 1)

    corps = lire
    av = corps["a_venir"]
    assert_equal [ "Cette semaine" ], av["cette_semaine"].map { _1["title"] }
    assert_equal [ "La suivante" ], av["semaine_prochaine"].map { _1["title"] }
    assert_equal [ "Plus tard" ], av["plus_tard"].map { _1["title"] }
    assert_equal aujourdhui.iso8601, av["cette_semaine"].first["jour"]

    # Il obéit aux filtres de l'écran, et ne dépend pas de la période affichée.
    moi = lire(scope: "moi", debut: (@lundi + 30).iso8601, fin: (@lundi + 36).iso8601)
    assert_equal [ "Cette semaine" ], moi["a_venir"].values.flatten.map { _1["title"] }
    assert_empty lire(show: "tasks")["a_venir"].values.flatten
  end

  test "« Plus tard » n'en garde que quatre" do
    fin_semaine = Date.current.end_of_week(:monday)
    6.times { |i| evenement("Loin #{i}", jour: fin_semaine + 15 + i) }
    assert_equal 4, lire["a_venir"]["plus_tard"].size
  end

  test "l'événement en cours ressort ; un événement fini ou annulé non" do
    maintenant = Time.current
    en_cours = evenement("En ce moment")
    en_cours.recordable.update_columns(starts_at: maintenant - 30.minutes, ends_at: maintenant + 30.minutes)
    fini = evenement("Fini")
    fini.recordable.update_columns(starts_at: maintenant - 3.hours, ends_at: maintenant - 2.hours)
    corps = get_semaine_courante
    assert corps.find { _1["title"] == "En ce moment" }["en_cours"]
    assert_not corps.find { _1["title"] == "En ce moment" }["reunion_en_cours"]
    assert_not corps.find { _1["title"] == "Fini" }["en_cours"]
  end

  test "une réunion démarrée est « réunion en cours », même toute la journée et avant sa fenêtre" do
    maintenant = Time.current
    demarree = evenement("Réunion démarrée", jour: @lundi + 3, all_day: true, meeting_mode: true)
    demarree.recordable.update_columns(meeting_started_at: maintenant)
    close = evenement("Réunion close", jour: @lundi + 3, all_day: true, meeting_mode: true)
    close.recordable.update_columns(meeting_started_at: maintenant - 2.hours, meeting_ended_at: maintenant - 1.hour)

    corps = lire["evenements"]
    live = corps.find { _1["title"] == "Réunion démarrée" }
    assert live["reunion_en_cours"]
    assert_not live["en_cours"]
    assert_not corps.find { _1["title"] == "Réunion close" }["reunion_en_cours"]
  end

  def get_semaine_courante
    get "/api/v1/agenda", params: { debut: (Date.current - 1).iso8601, fin: (Date.current + 1).iso8601 }
    JSON.parse(response.body)["agenda"]["evenements"]
  end

  test "l'abonnement iCal de chaque hub suit les filtres, et le flux répond avec le jeton" do
    evenement("Dans le flux")
    corps = lire(q: "flux", project_ids: [ @projet.id ], show: "events_tasks")
    abo = corps["abonnements"].find { _1["hub_id"] == @hub.id }
    assert abo
    uri = URI.parse(abo["url"])
    assert_equal "/calendar/feed", uri.path
    requete = Rack::Utils.parse_nested_query(uri.query)
    assert_equal @hub.id.to_s, requete["hub_id"]
    assert_equal "flux", requete["q"]
    assert_equal "events_tasks", requete["show"]
    assert_equal [ @projet.id.to_s ], requete["project_ids"]
    assert_equal "everyone", requete["scope"]

    delete session_path
    get abo["url"]
    assert_response :success
    assert_includes response.body, "Dans le flux"
  end

  test "l'abonnement « ce qui me concerne » le dit au flux, et un hub sans projet filtré n'a pas de lien" do
    corps = lire(scope: "moi")
    assert_equal "mine", Rack::Utils.parse_nested_query(URI.parse(corps["abonnements"].first["url"]).query)["scope"]

    sans = lire(project_ids: [ 0 ])
    assert_empty sans["abonnements"]
  end

  test "pas d'abonnement pour un hub dont la personne filtrée n'est pas membre" do
    # users(:two) n'est que dans Wallonie ; moi, dans Wallonie et Catalunya.
    assert_not Membership.exists?(user_id: @autre.id, hub_id: hubs(:catalunya).id)

    corps = lire(person_id: @autre.id)
    assert_equal @autre.id, corps["personne_id"]
    assert_equal [ @hub.id ], corps["abonnements"].map { _1["hub_id"] }

    assert_includes lire["abonnements"].map { _1["hub_id"] }, hubs(:catalunya).id
  end

  test "le jeton iCal permanent ne sort que pour la session de l'écran, jamais pour un jeton Bearer" do
    assert_not_empty lire["abonnements"]

    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "cli")
    get "/api/v1/agenda", params: { debut: @lundi.iso8601, fin: (@lundi + 6).iso8601 }, headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :success
    assert_equal [], JSON.parse(response.body)["agenda"]["abonnements"]
    assert_not_includes response.body, "calendar/feed"
  end

  test "les clés de pôle de chaque hub, pour y poser les pastilles allumées dans le flux" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    corps = lire
    poles = corps["abonnements"].find { _1["hub_id"] == @hub.id }["poles"]
    assert_equal academy.id.to_s, poles["academy"]
    assert_equal "none", poles["transversal"]
  end

  test "sans projet, la pastille d'un pôle des projets que je lis reste, à zéro événement" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    @projet.update!(pole: academy)
    assert_equal [ "academy" ], lire["poles"].map { _1["key"] }
    assert_empty lire["evenements"]
  end
end
