require "test_helper"

# v2, « Pour toi » (GET /api/v1/my/notifications, POST …/read). Ce que ce banc
# gèle :
# - « À toi de jouer » = mention, commentaire, message, assignation, check-in,
#   non lus, sans limite d'âge ; « Du nouveau » = le reste, 7 jours ;
# - une ligne par fil ; hors champ : Messagerie, boosts, rappels, création et
#   modification d'un événement ;
# - tous mes hubs, jamais un autre ; jamais les notifications d'un autre ;
# - « Fait » (ids) et « Tout vu » (sans ids, « Du nouveau » seulement).
class ApiMyNotificationsTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @projet.project_memberships.create!(user: @me)
    @selected_list = @projet.install_tool!(kind: "todoset", name: "Tâches", creator: @me).root_recording
    sign_in_as @me
  end

  def tache(title, projet: @projet, parent: @selected_list)
    Recording.compose!(bucket: projet, creator: @other_one, parent: parent, title: title, recordable: Todo.new)
  end

  def notif(recording, kind, quand: Time.current, pour: @me)
    Notification.create!(recipient: pour, actor: @other_one, recording: recording, kind: kind, created_at: quand)
  end

  def read
    get "/api/v1/my/notifications"
    assert_response :success
    JSON.parse(response.body)["my_notifications"]
  end

  def marquer(params = nil)
    post "/api/v1/my/notifications/read", params: params, as: :json, headers: { "Origin" => "http://www.example.com" }
  end

  def titres(rows) = rows.map { _1["title"] }

  test "à toi de jouer et du nouveau, rangés par nature" do
    notif(tache("Tailler les pommiers"), "mention", quand: 20.days.ago)
    notif(tache("Commander les plants"), "assignment")
    notif(tache("Semer"), "todo_completed")
    notif(tache("Vieux semis"), "todo_completed", quand: 8.days.ago)

    body = read
    assert_equal [ "Commander les plants", "Tailler les pommiers" ], titres(body["a_toi"])
    assert_equal [ "Semer" ], titres(body["du_nouveau"]), "le nouveau s'efface après 7 jours, l'action jamais"
    l = body["a_toi"].first
    assert_equal "t'a assigné", l["phrase"]
    assert_equal "Verger", l["project"]
    assert_equal @hub.id, l["hub_id"]
    assert_equal [ @other_one.display_name ], l["acteurs"]
  end

  test "attendent un geste : point proposé, appel aux points" do
    notif(tache("Point"), "agenda_proposal")
    notif(tache("Réunion"), "meeting_topics")
    body = read
    assert_equal [ "Point", "Réunion" ].sort, titres(body["a_toi"]).sort
  end

  test "plusieurs personnes : le verbe s'accorde ; jamais soi-même" do
    r = tache("Clôture")
    notif(r, "comment")
    Notification.create!(recipient: @me, actor: User.create!(full_name: "Zoé Exemple", email_address: "zoe@exemple.org", password: "password123"), recording: r, kind: "comment")
    Notification.create!(recipient: @me, actor: @me, recording: r, kind: "comment")
    l = read["a_toi"].first
    assert_equal "ont commenté", l["phrase"]
    assert_equal 2, l["acteurs_total"]
    assert_not_includes l["acteurs"], @me.display_name
  end

  test "seul sur la ligne : la phrase sans sujet" do
    Notification.create!(recipient: @me, actor: @me, recording: tache("Dossier"), kind: "vault_archive")
    l = read["du_nouveau"].first
    assert_equal "Ton archive est prête :", l["phrase"]
    assert_empty l["acteurs"]
  end

  test "une ligne par fil" do
    r = tache("Clôture")
    3.times { |i| notif(r, "comment", quand: i.minutes.ago) }
    rows = read["a_toi"]
    assert_equal 1, rows.size
    assert_equal 3, rows.first["count"]
    assert_equal 3, rows.first["ids"].size
  end

  test "hors champ : boosts, rappels, événements créés ou modifiés, et ce qui est lu" do
    %w[boost reminder created updated].each { |k| notif(tache("Écarté #{k}"), k) }
    notif(tache("Déjà lu"), "mention").update!(read_at: Time.current)
    notif(tache("Annulé"), "cancelled")
    body = read
    assert_empty body["a_toi"]
    assert_equal [ "Annulé" ], titres(body["du_nouveau"])
  end

  test "rien d'un autre hub ni d'une autre personne" do
    notif(tache("Pour l'autre"), "mention", pour: @other_one)
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    Notification.create!(recipient: @me, actor: @other_one, kind: "mention", hub: elsewhere)
    body = read
    assert_empty body["a_toi"]
    assert_not_includes body["hubs"].map { _1["id"] }, elsewhere.id
  end

  test "Fait : marque les ids donnés, seulement les miens" do
    mine = notif(tache("À moi"), "mention")
    own = notif(tache("À lui"), "mention", pour: @other_one)
    marquer(ids: [ mine.id, own.id ])
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["marked_read"]
    assert mine.reload.read?
    assert_not own.reload.read?
  end

  test "Fait vaut pour tout le fil, pas pour l'autre bloc" do
    r = tache("Clôture")
    old = notif(r, "comment", quand: 30.days.ago)
    recent = notif(r, "comment")
    info = notif(r, "todo_completed")
    marquer(ids: [ recent.id ])
    assert_equal 2, JSON.parse(response.body)["marked_read"]
    assert old.reload.read?
    assert_not info.reload.read?
  end

  test "Tout vu : vide du nouveau, laisse à toi de jouer ; ids vide ne vide rien" do
    action = notif(tache("Répondre"), "comment")
    info = notif(tache("Semer"), "todo_completed")
    former = notif(tache("Vieux semis"), "todo_completed", quand: 8.days.ago)

    marquer(ids: [])
    assert_response :success
    assert_equal 0, JSON.parse(response.body)["marked_read"]
    assert_not info.reload.read?

    marquer
    assert_response :success
    assert info.reload.read?
    assert former.reload.read?, "ce qui a quitté l'écran ne gonfle plus le badge"
    assert_not action.reload.read?, "« Tout vu » ne touche pas à ce qui attend un geste"
  end

  test "ids qui n'est pas une liste de nombres, ou trop longue : 422" do
    marquer(ids: "12")
    assert_response :unprocessable_entity
    marquer(ids: [ {} ])
    assert_response :unprocessable_entity
    marquer(ids: [ true ])
    assert_response :unprocessable_entity
    marquer(ids: (1..501).to_a)
    assert_response :unprocessable_entity
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/notifications"
    assert_response :unauthorized
  end

  # --- L'historique du hub (v1 `notifications#index`) --------------------------

  # Le hub de l'historique est le hub courant : X-Hub-Id le dit (la personne est
  # membre de Wallonie et de Catalunya).
  def historique
    get "/api/v1/my/notifications/history", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    JSON.parse(response.body)["notifications_history"]
  end

  test "historique : non lues et lues, du hub, une ligne par notification, avec de quoi agir" do
    a = notif(tache("Tailler"), "comment", quand: 3.minutes.ago)
    notif(a.recording, "comment", quand: 2.minutes.ago)
    read = notif(tache("Déjà vu"), "todo_completed")
    read.update!(read_at: Time.current)
    # Hors champ : la Messagerie (un salon), la notification d'un autre.
    channel = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    notif(channel, "chat")
    notif(tache("Pour l'autre"), "mention", pour: @other_one)

    body = historique
    assert_equal @hub.id, body["hub"]["id"]
    assert_equal [ "Tailler", "Tailler" ], titres(body["nouveautes"]), "une ligne par notification, pas par fil"
    assert_equal [ "Déjà vu" ], titres(body["precedentes"])
    l = body["nouveautes"].first
    assert_equal false, l["lue"]
    assert_equal true, l["arretable"]
    assert_equal @projet.id.to_s, l["groupe"]
    assert_equal "Verger", l["project"]
    assert_equal true, body["precedentes"].first["lue"]
  end

  test "historique : l'indice (appel aux points) et le brief du rappel J-5 comme en v1" do
    notif(tache("Réunion"), "meeting_topics")
    type = @hub.meeting_types.create!(name: "Semisto Day")
    agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    meeting = Recording.compose!(bucket: @projet, creator: @me, parent: agenda, title: "Semisto Day : automne",
                                 recordable: ScheduleEntry.new(starts_at: 4.days.from_now, meeting_type: type))
    meeting.recordable.agenda_items.create!(kind: "point", title: "Météo", position: 1)
    notif(meeting, "reminder")
    notif(tache("Simple"), "comment")

    rows = historique["nouveautes"].index_by { _1["title"] }
    assert_equal I18n.t("meeting_topics.invite"), rows["Réunion"]["indice"]
    assert_nil rows["Réunion"]["brief"]
    assert_nil rows["Simple"]["indice"]
    assert_nil rows["Simple"]["brief"]
    brief = rows["Semisto Day : automne"]["brief"]
    assert_match(/1 point à l'ordre du jour/, brief["phrase"])
    assert_equal "/schedule_entries/#{meeting.id}#ordre-du-jour", brief["url"]
    assert_nil rows["Semisto Day : automne"]["indice"]
  end

  test "historique : jamais un autre hub" do
    elsewhere = hubs(:catalunya)
    Notification.create!(recipient: @me, actor: @other_one, kind: "mention", hub: elsewhere, created_at: Time.current)
    assert_empty historique["nouveautes"]
  end

  test "historique : 100 lignes par bloc au plus" do
    r = tache("Fil long")
    101.times { notif(r, "comment") }
    assert_equal 100, historique["nouveautes"].size
  end

  test "historique : sans session, 401" do
    delete session_path
    get "/api/v1/my/notifications/history"
    assert_response :unauthorized
  end

  test "tout marquer lu : un seul groupe (le projet) quand group est donné" do
    other_project = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @me)
    other_project.project_memberships.create!(user: @me)
    list2 = other_project.install_tool!(kind: "todoset", name: "Tâches", creator: @me).root_recording
    a = notif(tache("Verger"), "comment")
    b = notif(tache("Potager", projet: other_project, parent: list2), "comment")
    post "/api/v1/notifications/read_all", params: { group: @projet.id.to_s }, as: :json,
                                           headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["marked_read"]
    assert a.reload.read?
    assert_not b.reload.read?
  end
end
