require "test_helper"

# v2, l'accueil unique (GET /api/v1/home). Ce que ce banc gèle :
# - les cinq blocs, dans l'ordre agir, semaine, projets, hub, toi ;
# - un bloc sans contenu vaut null (l'écran ne le montre pas) ;
# - « ta journée » = en retard + aujourd'hui, jamais plus loin ;
# - la semaine = mes événements des 7 prochains jours, pas ceux d'avant ni d'après ;
# - un projet n'apparaît dans « ce qui a bougé » que si QUELQU'UN D'AUTRE y a agi ;
# - aucune ligne d'un hub dont je ne suis pas membre.
class ApiHomeTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @moi).root_recording
    @liste = Recording.compose!(bucket: @projet, creator: @moi, parent: todoset, recordable: Todolist.new, title: "Chantier")
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    sign_in_as @moi
  end

  def accueil
    get "/api/v1/home"
    assert_response :success
    JSON.parse(response.body)["home"]
  end

  def tache(titre, due_on: nil)
    r = Recording.compose!(bucket: @projet, creator: @moi, parent: @liste, recordable: Todo.new(due_on: due_on), title: titre)
    r.recordable.assignees << @moi
    r
  end

  def evenement(titre, starts_at:)
    entry = ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 1.hour, location: "Les 4 Sources")
    Recording.compose!(bucket: @projet, creator: @moi, parent: @agenda, title: titre, recordable: entry)
    entry.schedule_entry_participants.create!(user: @moi)
    entry
  end

  test "les cinq blocs, dans l'ordre, et les hubs de la personne" do
    corps = accueil
    assert_equal %w[date hubs agir semaine projets hub toi], corps.keys
    assert_includes corps["hubs"].map { _1["id"] }, @hub.id
  end

  test "ta journée : en retard et aujourd'hui, pas demain" do
    tache("Commander les greffons", due_on: Date.current - 2)
    tache("Tailler les pommiers", due_on: Date.current)
    tache("Préparer l'AG", due_on: Date.current + 3)
    tache("Sans échéance")

    agir = accueil["agir"]
    assert_equal [ "Commander les greffons", "Tailler les pommiers" ], agir["taches_du_jour"].map { _1["title"] }
    assert_equal 1, agir["taches_en_retard"]
    assert agir["taches_ouvertes"] >= 4
    assert_equal @hub.id, agir["taches_du_jour"].first["hub_id"]
  end

  test "ta journée : puis mes tâches « à suivre », cinq au plus, le reste compté" do
    tache("En retard", due_on: Date.current - 1)
    a_suivre = tache("Choisie à la main")
    UpNextItem.toggle!(user: @moi, recording: a_suivre)
    6.times { |i| tache("Plus tard #{i}", due_on: Date.current + 5) }

    agir = accueil["agir"]
    assert_equal [ "En retard", "Choisie à la main" ], agir["taches_du_jour"].map { _1["title"] }
    assert agir["taches_du_jour"].last["prioritaire"]
    assert_equal agir["taches_ouvertes"] - 2, agir["autres_taches"]

    7.times { |i| tache("Urgente #{i}", due_on: Date.current) }
    agir = accueil["agir"]
    assert_equal 5, agir["taches_du_jour"].size, "jamais la liste entière"
  end

  test "la semaine : mes événements des 7 prochains jours seulement" do
    evenement("Hier", starts_at: 1.day.ago)
    evenement("Chantier participatif", starts_at: 2.days.from_now)
    evenement("Dans trois semaines", starts_at: 21.days.from_now)

    titres = accueil["semaine"].map { _1["title"] }
    assert_equal [ "Chantier participatif" ], titres
  end

  test "projets : seulement ce que d'autres ont fait bouger" do
    projets = accueil["projets"]
    assert_empty projets["a_bouge"].select { _1["id"] == @projet.id }, "mes propres gestes ne comptent pas"

    arroser = Recording.compose!(bucket: @projet, creator: @autre, parent: @liste, recordable: Todo.new, title: "Arroser")
    arroser.record_event!(actor: @autre, action: "created")
    projets = accueil["projets"]
    ligne = projets["a_bouge"].find { _1["id"] == @projet.id }
    assert ligne, "le projet où un autre a agi apparaît"
    assert ligne["evenements"].positive?
  end

  test "aucune ligne d'un hub dont je ne suis pas membre" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    # Le décor d'un hub étranger se pose au nom de son admin, pas du mien.
    Current.set(user: @autre, hub: ailleurs) do
      projet = Project.create!(hub: ailleurs, name: "Ailleurs", kind: "circle", creator: @autre)
      projet.project_memberships.create!(user: @autre)
      todoset = projet.install_tool!(kind: "todoset", name: "À faire", creator: @autre).root_recording
      liste = Recording.compose!(bucket: projet, creator: @autre, parent: todoset, recordable: Todolist.new, title: "L")
      r = Recording.compose!(bucket: projet, creator: @autre, parent: liste, recordable: Todo.new(due_on: Date.current), title: "Pas pour moi")
      r.recordable.assignees << @moi
    end

    corps = accueil
    assert_not_includes corps["hubs"].map { _1["id"] }, ailleurs.id
    titres = Array(corps.dig("agir", "taches_du_jour")).map { _1["title"] }
    assert_not_includes titres, "Pas pour moi"
  end

  test "une mention dans un salon n'est pas comptée deux fois (déjà dans les messages)" do
    salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    tache = tache("Greffer", due_on: Date.current)
    Notification.create!(recipient: @moi, actor: @autre, recording: salon, kind: "mention", hub: @hub)
    Notification.create!(recipient: @moi, actor: @autre, recording: tache, kind: "mention", hub: @hub)

    agir = accueil["agir"]
    assert_equal 1, agir["mentions_non_lues"]
    assert_equal [ tache.id ], agir["mentions"].map { _1["recording_id"] }
  end

  test "un événement annulé reste dans la semaine, marqué annulé" do
    entry = evenement("Taille annulée", starts_at: 2.days.from_now)
    entry.update_columns(cancelled_at: Time.current)
    ligne = accueil["semaine"].find { _1["title"] == "Taille annulée" }
    assert ligne["cancelled"]
  end

  test "une tâche du projet builder (ouvert à tout le réseau) ne revient pas une fois par hub" do
    assert @moi.memberships.exists?(hub: hubs(:catalunya)), "le décor : deux hubs"
    builder = Project.create!(hub: @hub, name: "Builder", kind: "builder", creator: @moi)
    todoset = builder.install_tool!(kind: "todoset", name: "À faire", creator: @moi).root_recording
    liste = Recording.compose!(bucket: builder, creator: @moi, parent: todoset, recordable: Todolist.new, title: "Demandes")
    r = Recording.compose!(bucket: builder, creator: @moi, parent: liste, recordable: Todo.new(due_on: Date.current), title: "Demande du réseau")
    r.recordable.assignees << @moi

    lignes = accueil["agir"]["taches_du_jour"].select { _1["id"] == r.id }
    assert_equal 1, lignes.size
    assert_equal @hub.id, lignes.first["hub_id"], "le hub de son projet, pas celui de la boucle"
  end

  test "un bloc sans contenu vaut null" do
    corps = accueil
    assert_nil corps["semaine"], "aucun événement : pas de bloc semaine"
  end

  test "sans session, l'accueil est refusé" do
    delete session_path
    get "/api/v1/home"
    assert_response :unauthorized
  end
end
