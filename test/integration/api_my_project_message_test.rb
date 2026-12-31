require "test_helper"

# v2, la page d'un message (GET /api/v1/my/projects/:project_id/messages/:id).
# Ce que ce banc gèle :
# - le membre lit le message : titre, catégorie, auteur, date, corps RENDU et
#   assaini par ActionText, commentaires (auteur, date, corps assaini), boosts,
#   abonnés et mon abonnement ;
# - le projet se résout dans SON hub, sans X-Hub-Id, comme l'onglet ;
# - un message d'un autre projet, à la corbeille, hors d'un tableau visible :
#   404 ; une session Academy fermée, un hub qui n'est pas le mien : 404 ;
# - les gestes passent par la spine avec le hub du projet en X-Hub-Id :
#   commenter et suivre marchent pour un membre, et un lecteur (projet sur
#   invitation dont je ne suis pas) est refusé en 403 read_only_project ;
# - sans session, 401.
class ApiMyProjectMessageTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def projet(name, membres: [ @me ], hub: @hub, createur: @other_one, **attrs)
    Current.set(user: createur, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: createur, access: "invite_only", **attrs)
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @table = p.install_tool!(kind: "message_board", creator: createur).root_recording
      p
    end
  end

  def poster(project, title, corps: "<p>Rendez-vous samedi au verger.</p>", auteur: @other_one)
    Current.set(user: auteur, hub: project.hub) do
      table = Recording.find_by!(bucket: project, recordable_type: "MessageBoard")
      r = Recording.compose!(bucket: project, creator: auteur, parent: table, recordable: Message.new, title: title)
      r.recordable.update!(body: corps)
      r
    end
  end

  def comment(message, text = "<p>Merci !</p>")
    Current.set(user: @other_one, hub: message.bucket.hub) do
      Recording.compose!(bucket: message.bucket, creator: @other_one, parent: message, recordable: Comment.new(body: text))
    end
  end

  def read(project, message)
    get "/api/v1/my/projects/#{project.id}/messages/#{message.id}"
    assert_response :success
    JSON.parse(response.body)["project_message"]
  end

  test "un membre lit le message : corps assaini, commentaires, boosts, abonnés" do
    orchard = projet("Verger")
    MessageCategory.seed_defaults!(orchard)
    announcement = MessageCategory.where(bucket: orchard).ordered.first
    m = poster(orchard, "Taille d'hiver",
               corps: %(<p>Lire <a href="https://exemple.org/guide">le guide</a></p><script>alert(1)</script><a href="javascript:alert(2)">piège</a>))
    Current.set(user: @other_one, hub: @hub) { m.recordable.categorize!(announcement) }
    comment(m, "<p>Je viens <strong>samedi</strong>.</p><img src=x onerror=alert(3)>")
    Current.set(user: @other_one, hub: @hub) do
      m.boost!(booster: @other_one, content: "👏")
      m.subscribe!(@other_one)
    end

    body = read(orchard, m)
    assert body.dig("projet", "writable")
    assert_equal @table.id, body.dig("tableau", "id")
    assert body.dig("tableau", "premier")
    message = body["message"]
    assert_equal "Taille d'hiver", message["title"]
    assert_equal announcement.label, message.dig("category", "label")
    assert_equal @other_one.display_name, message.dig("auteur", "name")
    assert_includes message["body_html"], %(<a href="https://exemple.org/guide">le guide</a>)
    assert_not_includes message["body_html"], "<script"
    assert_not_includes message["body_html"], "javascript:"

    assert_equal 1, body["commentaires"].size
    c = body["commentaires"].first
    assert_equal @other_one.display_name, c.dig("auteur", "name")
    assert_includes c["body_html"], "<strong>samedi</strong>"
    assert_not_includes c["body_html"], "onerror"
    assert_equal "internal", c["nature"]

    assert_equal [ "👏" ], body["boosts"].map { _1["content"] }
    assert_equal [ false ], body["boosts"].map { _1["mine"] } # le boost d'un autre ne se retire pas
    assert_includes body["abonnes"].map { _1["id"] }, @other_one.id
    assert_not body["abonne"]
  end

  test "le projet se résout dans son hub, sans X-Hub-Id" do
    elsewhere = hubs(:catalunya)
    p = projet("Huerta", hub: elsewhere)
    m = poster(p, "Hola")
    body = read(p, m)
    assert_equal elsewhere.id, body.dig("projet", "hub_id")
    assert_equal "Hola", body.dig("message", "title")
  end

  test "commenter et suivre par la spine, avec le hub du projet en X-Hub-Id" do
    p = projet("Huerta", hub: hubs(:catalunya))
    m = poster(p, "Hola")
    headers = ORIGIN.merge("X-Hub-Id" => p.hub_id.to_s)

    post "/api/v1/recordings/#{m.id}/comments", params: { body: "<p>J'arrive</p>" }, headers: headers, as: :json
    assert_response :created
    post "/api/v1/recordings/#{m.id}/subscription", headers: headers
    assert_response :no_content
    body = read(p, m)
    assert_includes body["commentaires"].last["body_html"], "J'arrive"
    assert body["abonne"]

    delete "/api/v1/recordings/#{m.id}/subscription", headers: headers
    assert_response :no_content
    assert_not read(p, m)["abonne"]
  end

  test "lecteur d'un projet sur invitation : lit, mais commenter et suivre sont refusés" do
    p = projet("Standard fermé", membres: [])
    m = poster(p, "Compte rendu")
    body = read(p, m)
    assert_not body.dig("projet", "writable")

    headers = ORIGIN.merge("X-Hub-Id" => p.hub_id.to_s)
    post "/api/v1/recordings/#{m.id}/comments", params: { body: "<p>Intrus</p>" }, headers: headers, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    post "/api/v1/recordings/#{m.id}/subscription", headers: headers
    assert_response :forbidden
    # Lire n'écrit pas sur le projet : l'ouverture marque lu, comme en v1.
    post "/api/v1/recordings/#{m.id}/read", headers: headers
    assert_response :no_content
  end

  test "un second tableau : `premier` le dit, pour revenir au bon onglet" do
    p = projet("Verger")
    second = Current.set(user: @other_one, hub: @hub) { p.install_tool!(kind: "message_board", name: "Annonces", creator: @other_one).root_recording }
    m = Current.set(user: @other_one, hub: @hub) do
      Recording.compose!(bucket: p, creator: @other_one, parent: second, recordable: Message.new, title: "Sur le second")
    end
    body = read(p, m)
    assert_equal second.id, body.dig("tableau", "id")
    assert_not body.dig("tableau", "premier")
  end

  test "message d'un autre projet, à la corbeille, ou pas un message : 404" do
    orchard = projet("Verger")
    elsewhere = projet("Ailleurs")
    m = poster(elsewhere, "Pas ici")
    get "/api/v1/my/projects/#{orchard.id}/messages/#{m.id}"
    assert_response :not_found

    discarded = poster(orchard, "Jeté")
    discarded.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{orchard.id}/messages/#{discarded.id}"
    assert_response :not_found

    get "/api/v1/my/projects/#{orchard.id}/messages/#{@table.id}"
    assert_response :not_found
  end

  test "session Academy fermée et hub dont je ne suis pas membre : 404" do
    p = projet("Session fermée", membres: [], kind: "academy")
    m = poster(p, "Coordination")
    get "/api/v1/my/projects/#{p.id}/messages/#{m.id}"
    assert_response :not_found
    assert_not_includes response.body, "Coordination"

    elsewhere = hubs(:catalunya)
    q = projet("Secret", hub: elsewhere, membres: [])
    n = poster(q, "Confidentiel")
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{q.id}/messages/#{n.id}"
    assert_response :not_found
    assert_not_includes response.body, "Confidentiel"
  end

  test "sans session : 401" do
    p = projet("Verger")
    m = poster(p, "Verger")
    reset!
    get "/api/v1/my/projects/#{p.id}/messages/#{m.id}"
    assert_response :unauthorized
  end
  test "une image jointe pointe vers l'hôte de la requête, jamais vers example.org" do
    p = projet("Verger")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    m = poster(p, "Le plan", corps: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    html = read(p, m).dig("message", "body_html")
    assert_includes html, "<img"
    assert_not_includes html, "example.org"
    srcs = Nokogiri::HTML5.fragment(html).css("img").map { _1["src"] }
    assert srcs.all? { |src| src.start_with?("/") || src.start_with?("http://www.example.com/") }, srcs.inspect
  end

  test "ouvrir le message note la visite" do
    p = projet("Verger")
    m = poster(p, "Visité")
    read(p, m)
    assert RecordingVisit.exists?(user: @me, recording: m)
  end

  test "les titres du texte riche descendent sous ceux de la page" do
    p = projet("Verger")
    m = poster(p, "Titres", corps: "<h1>Grand</h1><p>texte</p>")
    comment(m, "<h1>Un</h1><h2>Deux</h2>")
    body = read(p, m)
    assert_includes body.dig("message", "body_html"), "<h2>Grand</h2>"
    assert_not_includes body.dig("message", "body_html"), "<h1"
    html = body["commentaires"].first["body_html"]
    assert_includes html, "<h3>Un</h3>"
    assert_includes html, "<h3>Deux</h3>"
  end

  test "un commentaire avec note vocale le dit" do
    p = projet("Verger")
    m = poster(p, "Vocal")
    c = comment(m)
    Current.set(user: @other_one, hub: @hub) do
      c.recordable.voice_note.attach(io: file_fixture("voice-note.webm").open, filename: "note.webm", content_type: "audio/webm")
    end
    body = read(p, m)
    assert body["commentaires"].first["note_vocale"]
    assert_not body.dig("message", "note_vocale")
  end

  test "un @identifiant posté comme le fait l'écran crée la mention et la notification" do
    p = projet("Verger")
    m = poster(p, "Mentions")
    headers = ORIGIN.merge("X-Hub-Id" => p.hub_id.to_s)
    post "/api/v1/recordings/#{m.id}/comments", params: { body: "<p>@#{@other_one.handle} tu viens ?</p>" }, headers: headers, as: :json
    assert_response :created
    comment = Recording.find(response.parsed_body.dig("recording", "id"))
    assert Mention.exists?(mentionable: comment, mentioned_user: @other_one, mentioner: @me)
    assert Notification.exists?(recipient: @other_one, kind: "mention")
  end
end
