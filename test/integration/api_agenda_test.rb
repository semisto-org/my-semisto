require "test_helper"

# v2, l'Agenda de la couche perso (GET /api/v1/agenda). Ce que ce banc gèle :
# - les événements de la période, tous mes hubs, avec leur hub et leur pôle ;
# - « Mon agenda » = je participe OU j'organise ;
# - un événement annulé reste là, marqué ;
# - les occurrences d'une série, jamais sa règle ;
# - une séance de vitrine Academy passe, sans porte vers la session (lien du site) ;
# - rien d'un hub dont je ne suis pas membre ;
# - les congés scolaires et les anniversaires du hub ;
# - la période est bornée (62 jours) et une période à l'envers est refusée.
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
    assert_equal [ "transversal" ], corps["poles"].map { _1["key"] }
    assert_equal e["pole"], corps["poles"].first["key"]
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

  test "sans session : 401" do
    delete session_path
    get "/api/v1/agenda"
    assert_response :unauthorized
  end
end
