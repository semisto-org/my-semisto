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
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update!(role: "member") # un admin du hub écrit partout
    sign_in_as @moi
  end

  def projet(nom, membres: [ @moi ], hub: @hub, createur: @autre, **attrs)
    Current.set(user: createur, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: createur, access: "invite_only", **attrs)
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @tableau = p.install_tool!(kind: "message_board", creator: createur).root_recording
      p
    end
  end

  def poster(projet, titre, corps: "<p>Rendez-vous samedi au verger.</p>", auteur: @autre)
    Current.set(user: auteur, hub: projet.hub) do
      tableau = Recording.find_by!(bucket: projet, recordable_type: "MessageBoard")
      r = Recording.compose!(bucket: projet, creator: auteur, parent: tableau, recordable: Message.new, title: titre)
      r.recordable.update!(body: corps)
      r
    end
  end

  def commenter(message, texte = "<p>Merci !</p>")
    Current.set(user: @autre, hub: message.bucket.hub) do
      Recording.compose!(bucket: message.bucket, creator: @autre, parent: message, recordable: Comment.new(body: texte))
    end
  end

  def lire(projet, message)
    get "/api/v1/my/projects/#{projet.id}/messages/#{message.id}"
    assert_response :success
    JSON.parse(response.body)["project_message"]
  end

  test "un membre lit le message : corps assaini, commentaires, boosts, abonnés" do
    verger = projet("Verger")
    MessageCategory.seed_defaults!(verger)
    annonce = MessageCategory.where(bucket: verger).ordered.first
    m = poster(verger, "Taille d'hiver",
               corps: %(<p>Lire <a href="https://exemple.org/guide">le guide</a></p><script>alert(1)</script><a href="javascript:alert(2)">piège</a>))
    Current.set(user: @autre, hub: @hub) { m.recordable.categorize!(annonce) }
    commenter(m, "<p>Je viens <strong>samedi</strong>.</p><img src=x onerror=alert(3)>")
    Current.set(user: @autre, hub: @hub) do
      m.boost!(booster: @autre, content: "👏")
      m.subscribe!(@autre)
    end

    corps = lire(verger, m)
    assert corps.dig("projet", "writable")
    assert_equal @tableau.id, corps.dig("tableau", "id")
    assert corps.dig("tableau", "premier")
    message = corps["message"]
    assert_equal "Taille d'hiver", message["title"]
    assert_equal annonce.label, message.dig("category", "label")
    assert_equal @autre.display_name, message.dig("auteur", "name")
    assert_includes message["body_html"], %(<a href="https://exemple.org/guide">le guide</a>)
    assert_not_includes message["body_html"], "<script"
    assert_not_includes message["body_html"], "javascript:"

    assert_equal 1, corps["commentaires"].size
    c = corps["commentaires"].first
    assert_equal @autre.display_name, c.dig("auteur", "name")
    assert_includes c["body_html"], "<strong>samedi</strong>"
    assert_not_includes c["body_html"], "onerror"
    assert_equal "internal", c["nature"]

    assert_equal [ "👏" ], corps["boosts"].map { _1["content"] }
    assert_includes corps["abonnes"].map { _1["id"] }, @autre.id
    assert_not corps["abonne"]
    assert_not corps["commentaires_clos"]
  end

  test "le projet se résout dans son hub, sans X-Hub-Id" do
    ailleurs = hubs(:catalunya)
    p = projet("Huerta", hub: ailleurs)
    m = poster(p, "Hola")
    corps = lire(p, m)
    assert_equal ailleurs.id, corps.dig("projet", "hub_id")
    assert_equal "Hola", corps.dig("message", "title")
  end

  test "commenter et suivre par la spine, avec le hub du projet en X-Hub-Id" do
    p = projet("Huerta", hub: hubs(:catalunya))
    m = poster(p, "Hola")
    entetes = ORIGINE.merge("X-Hub-Id" => p.hub_id.to_s)

    post "/api/v1/recordings/#{m.id}/comments", params: { body: "<p>J'arrive</p>" }, headers: entetes, as: :json
    assert_response :created
    post "/api/v1/recordings/#{m.id}/subscription", headers: entetes
    assert_response :no_content
    corps = lire(p, m)
    assert_includes corps["commentaires"].last["body_html"], "J'arrive"
    assert corps["abonne"]

    delete "/api/v1/recordings/#{m.id}/subscription", headers: entetes
    assert_response :no_content
    assert_not lire(p, m)["abonne"]
  end

  test "lecteur d'un projet sur invitation : lit, mais commenter et suivre sont refusés" do
    p = projet("Standard fermé", membres: [])
    m = poster(p, "Compte rendu")
    corps = lire(p, m)
    assert_not corps.dig("projet", "writable")

    entetes = ORIGINE.merge("X-Hub-Id" => p.hub_id.to_s)
    post "/api/v1/recordings/#{m.id}/comments", params: { body: "<p>Intrus</p>" }, headers: entetes, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    post "/api/v1/recordings/#{m.id}/subscription", headers: entetes
    assert_response :forbidden
    # Lire n'écrit pas sur le projet : l'ouverture marque lu, comme en v1.
    post "/api/v1/recordings/#{m.id}/read", headers: entetes
    assert_response :no_content
  end

  test "commentaires clos : signalés" do
    p = projet("Verger")
    m = poster(p, "Clos")
    Current.set(user: @autre, hub: @hub) { m.close_comments!(by: @autre) }
    assert lire(p, m)["commentaires_clos"]
  end

  test "un second tableau : `premier` le dit, pour revenir au bon onglet" do
    p = projet("Verger")
    second = Current.set(user: @autre, hub: @hub) { p.install_tool!(kind: "message_board", name: "Annonces", creator: @autre).root_recording }
    m = Current.set(user: @autre, hub: @hub) do
      Recording.compose!(bucket: p, creator: @autre, parent: second, recordable: Message.new, title: "Sur le second")
    end
    corps = lire(p, m)
    assert_equal second.id, corps.dig("tableau", "id")
    assert_not corps.dig("tableau", "premier")
  end

  test "message d'un autre projet, à la corbeille, ou pas un message : 404" do
    verger = projet("Verger")
    ailleurs = projet("Ailleurs")
    m = poster(ailleurs, "Pas ici")
    get "/api/v1/my/projects/#{verger.id}/messages/#{m.id}"
    assert_response :not_found

    jete = poster(verger, "Jeté")
    jete.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{verger.id}/messages/#{jete.id}"
    assert_response :not_found

    get "/api/v1/my/projects/#{verger.id}/messages/#{@tableau.id}"
    assert_response :not_found
  end

  test "session Academy fermée et hub dont je ne suis pas membre : 404" do
    p = projet("Session fermée", membres: [], kind: "academy")
    m = poster(p, "Coordination")
    get "/api/v1/my/projects/#{p.id}/messages/#{m.id}"
    assert_response :not_found
    assert_not_includes response.body, "Coordination"

    ailleurs = hubs(:catalunya)
    q = projet("Secret", hub: ailleurs, membres: [])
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
end
