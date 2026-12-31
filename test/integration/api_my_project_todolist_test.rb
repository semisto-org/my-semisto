require "test_helper"

# v2, la page d'une liste de tâches (GET /api/v1/my/projects/:id/todolists/:id)
# et les gestes qu'elle emprunte aux portes existantes (créer : POST
# /todosets/:id/todolists ; renommer et décrire : PATCH /todolists/:id ;
# archiver : POST /recordings/:id/archive). Ce que ce banc gèle :
# - la matière de la page v1 (`todolists#show`) : titre, description rendue,
#   fraction, tâches hors groupe, groupes, accomplies, fil ;
# - quelles listes ont une page : une liste ordinaire de l'outil Tâches du
#   projet, active ou archivée ; jamais la liste système des tâches libres,
#   jamais une liste d'un autre projet, jamais une liste à la corbeille ;
# - qui lit et qui écrit : comme l'onglet Tâches.
class ApiMyProjectTodolistTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com".freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @projet, @todoset = projet("Verger", membre: true)
    sign_in_as @me
  end

  def backstage(&) = Current.set(session: nil, user: @other_one, &)

  def projet(name, membre: false, hub: @hub, **attrs)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, **attrs)
      p.project_memberships.create!(user: @me) if membre
      p.project_memberships.create!(user: @other_one)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @other_one).root_recording ]
    end
  end

  def liste(title, parent: @todoset, projet: @projet, description: nil)
    backstage { Todolist.add_to!(parent, creator: @other_one, title: title, description: description) }
  end

  def groupe(title, list)
    backstage { Recording.compose!(bucket: @projet, creator: @other_one, parent: list, recordable: TodoGroup.new, title: title) }
  end

  def tache(container, title, completed: false, projet: @projet)
    backstage do
      rec = Recording.compose!(bucket: projet, creator: @other_one, parent: container, recordable: Todo.new, title: title)
      rec.recordable.complete!(by: @other_one) if completed
      rec
    end
  end

  def read(list_id, project_id = @projet.id)
    get "/api/v1/my/projects/#{project_id}/todolists/#{list_id}"
    assert_response :success
    JSON.parse(response.body)["project_todolist"]
  end

  def ecrire(verb, path, body, hub: @hub)
    send(verb, path, params: body.to_json,
                        headers: { "Content-Type" => "application/json", "Origin" => ORIGIN, "X-Hub-Id" => hub.id.to_s })
  end

  def titres(tasks) = tasks.map { _1["title"] }

  test "membre : la liste, sa description rendue, sa fraction, ses groupes et ses accomplies" do
    spring = liste("Printemps", description: "<div>Avant <strong>avril</strong>.</div>")
    tache(spring, "Tailler les pommiers")
    tache(spring, "Pailler", completed: true)
    seedling = groupe("Semis", spring)
    tache(seedling, "Semer les fèves")
    tache(seedling, "Arroser", completed: true)

    body = read(spring.id)
    assert_equal({ "id" => @projet.id, "name" => "Verger", "hub_id" => @hub.id, "archived" => false, "read_only" => false, "collectif" => false, "writable" => true }, body["projet"])
    assert_equal @todoset.id, body["todoset"]["id"]
    l = body["liste"]
    assert_equal [ spring.id, "Printemps", "active" ], l.values_at("id", "title", "status")
    assert_includes l["description_html"], "<strong>avril</strong>"
    assert_equal [ "Tailler les pommiers" ], titres(l["taches"])
    assert_equal [ [ "Semis", [ "Semer les fèves" ] ] ], l["groupes"].map { [ _1["title"], titres(_1["taches"]) ] }
    assert_equal [ "Pailler", "Arroser" ], titres(l["terminees"])
    assert_equal({ "done" => 2, "total" => 4 }, body["fraction"])
    assert_equal [], body["commentaires"]
    assert body["edit"]["description_editable"]
    assert_includes body["edit"]["description_source_html"], "avril"
  end

  test "créer une liste, la renommer, la décrire, l'archiver : les portes existantes" do
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todolists", { title: "Été", description: "<div>Les fruits rouges.</div>" }
    assert_response :created
    # La forme que lit l'écran « Nouvelle liste » pour poser le focus.
    id = JSON.parse(response.body).dig("recording", "id")
    assert id, response.body
    assert_equal "Été", read(id)["liste"]["title"]

    ecrire :patch, "/api/v1/todolists/#{id}", { title: "Été 2027", description: "<div>Cassis et groseilles.</div>" }
    assert_response :success
    body = read(id)
    assert_equal "Été 2027", body["liste"]["title"]
    assert_includes body["liste"]["description_html"], "Cassis"

    ecrire :post, "/api/v1/recordings/#{id}/archive", {}
    assert_response :success
    assert_equal "archived", read(id)["liste"]["status"]
  end

  test "la liste système des tâches libres, une liste à la corbeille, une liste d'un autre projet : introuvables" do
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Jetée" }
    assert_response :created
    free = @todoset.loose_todolist
    assert free
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{free.id}"
    assert_response :not_found

    discarded = liste("Jetée")
    backstage { discarded.trash! }
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{discarded.id}"
    assert_response :not_found

    neighbour, todoset_neighbour = projet("Potager", membre: true)
    elsewhere = liste("Ailleurs", parent: todoset_neighbour, projet: neighbour)
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{elsewhere.id}"
    assert_response :not_found
    assert_equal "Ailleurs", read(elsewhere.id, neighbour.id)["liste"]["title"]
  end

  test "projet sur invitation dont je ne suis pas membre : lecture seule, sans édition, écriture refusée" do
    closed, todoset = projet("Pépinière", access: "invite_only")
    l = liste("Boutures", parent: todoset, projet: closed)

    body = read(l.id, closed.id)
    assert body["projet"]["read_only"]
    assert_not body["projet"]["writable"]
    assert_nil body["edit"]

    ecrire :patch, "/api/v1/todolists/#{l.id}", { title: "Intrus" }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    ecrire :post, "/api/v1/todosets/#{todoset.id}/todolists", { title: "Intrus" }
    assert_response :forbidden
    assert_equal "Boutures", l.reload.title
  end

  test "session Academy sur invitation dont je ne suis pas membre : introuvable" do
    session, todoset = projet("Session fermée", kind: "academy", access: "invite_only")
    l = liste("Accueil", parent: todoset, projet: session)
    get "/api/v1/my/projects/#{session.id}/todolists/#{l.id}"
    assert_response :not_found
  end

  test "un projet d'un hub dont je ne suis pas membre : introuvable" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    project_elsewhere, todoset = projet("Ailleurs", hub: elsewhere, membre: true, access: "all_access")
    l = liste("Là-bas", parent: todoset, projet: project_elsewhere)
    get "/api/v1/my/projects/#{project_elsewhere.id}/todolists/#{l.id}"
    assert_response :not_found
  end

  test "un outil Tâches éteint dans le hub : introuvable" do
    l = liste("Printemps")
    @hub.disable_tool!("todoset")
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{l.id}"
    assert_response :not_found
  end

  test "ouvrir la liste laisse une visite, comme todolists#show" do
    l = liste("Printemps")
    assert_difference -> { RecordingVisit.where(user: @me, recording: l).count }, 1 do
      read(l.id)
    end
  end

  test "un jeton sans le scope projecto est refusé ; sans session : 401" do
    l = liste("Printemps")
    delete session_path
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{l.id}"
    assert_response :unauthorized
    token = ApiToken.create!(user: @me, hub: @hub, name: "Planto seul", scopes: %w[planto])
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{l.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  def blob_png(name)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: name, content_type: "image/png")
  end

  def direct_upload(octets: "carte du verger", user: @me)
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: "carte.txt", byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "la description d'une liste garde ses fichiers : reprise dans l'éditeur, fichier neuf pris, étranger retiré" do
    kept = blob_png("plan.png")
    foreign = blob_png("autre.png")
    l = liste("Printemps", description: %(<p>Le plan</p><action-text-attachment sgid="#{kept.attachable_sgid}"></action-text-attachment>))

    edit = read(l.id)["edit"]
    assert edit["description_editable"]
    assert_equal 1, Nokogiri::HTML5.fragment(edit["description_source_html"]).css("action-text-attachment[sgid]").size

    body = edit["description_source_html"] +
            %(<action-text-attachment signed-id="#{direct_upload}"></action-text-attachment>) +
            %(<action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>)
    ecrire(:patch, "/api/v1/todolists/#{l.id}", { description: body })
    assert_response :success
    assert_equal %w[plan.png carte.txt], l.recordable.reload.description.body.attachments.map { _1.attachable.filename.to_s }

    ecrire(:patch, "/api/v1/todolists/#{l.id}", { description: %(<p>x</p><action-text-attachment signed-id="#{direct_upload(user: @other_one)}"></action-text-attachment>) })
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH /todolists/{id} : une description avec une vidéo brute s'édite, la vidéo ressort intacte" do
    video = %(<video src="https://exemple.org/v.mp4"></video>)
    l = liste("Printemps", description: "<p>Avant</p>")
    ActionText::RichText.where(record: l.recordable, name: "description").update_all(body: %(<p>Avant</p>#{video}))
    edit = read(l.id)["edit"]
    assert edit["description_editable"]
    assert_includes edit["description_source_html"], "<bloc-garde"
    assert_not_includes edit["description_source_html"], "<video"
    ecrire :patch, "/api/v1/todolists/#{l.id}", { title: "Été", description: edit["description_source_html"].sub("Avant", "Après") }
    assert_response :success
    assert_equal "Été", l.reload.title
    assert_includes l.recordable.reload.description.body.to_html, "Après"
    assert_includes l.recordable.description.body.to_html, video

    # Le bloc brut STOCKÉ revient (client Bearer qui a relu le corps), une seule fois ; une autre vidéo brute jamais.
    other = %(<video src="https://exemple.org/autre.mp4"></video>)
    ecrire :patch, "/api/v1/todolists/#{l.id}", { description: %(<p>Neuf</p>#{video}#{video}#{other}) }
    assert_response :success
    body = l.recordable.reload.description.body.to_html
    assert_equal 1, body.scan(video).size, "le bloc stocké brut reste, une seule fois"
    assert_not_includes body, "autre.mp4", "une vidéo brute du client n'est jamais écrite"
  end

  def as_bearer(verb, path, params)
    token = ApiToken.create!(user: @me, hub: @hub, name: "projets", scopes: %w[projecto])
    delete session_path
    send(verb, "/api/v1#{path}", params: params, as: :json, headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s })
  end

  test "PATCH /todolists/{id} par jeton Bearer : sgid étranger retiré, fichier réservé dans un autre hub refusé" do
    foreign = blob_png("autre.png")
    l = liste("Printemps")
    as_bearer(:patch, "/todolists/#{l.id}", description: %(<p>x</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>))
    assert_response :success
    assert_equal 0, l.recordable.reload.description.body.attachments.size

    blob = ApiDirectUpload.reserve!(user: @me, hub: hubs(:catalunya), filename: "ailleurs.txt", byte_size: 3,
                                    checksum: OpenSSL::Digest::MD5.base64digest("abc"), content_type: "text/plain")
    blob.upload(StringIO.new("abc"))
    as_bearer(:patch, "/todolists/#{l.id}", description: %(<p>y</p><action-text-attachment signed-id="#{blob.signed_id}"></action-text-attachment>))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
  end

  test "POST /todosets/{id}/todolists : la description passe par la même porte, un sgid étranger est retiré" do
    foreign = blob_png("autre.png")
    ecrire(:post, "/api/v1/todosets/#{@todoset.id}/todolists", { title: "Été", description: %(<p>Plan</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment><action-text-attachment signed-id="#{direct_upload}"></action-text-attachment>) })
    assert_response :created
    created = Recording.find_by!(recordable_type: "Todolist", title: "Été")
    assert_equal %w[carte.txt], created.recordable.description.body.attachments.map { _1.attachable.filename.to_s }
  end

  test "une description avec un tableau : l'éditeur la reprend et son HTML source garde le tableau" do
    l = liste("Printemps", description: "<table><tr><td>Pommier</td></tr></table>")
    edit = read(l.id)["edit"]
    assert edit["description_editable"]
    assert_includes edit["description_source_html"], "<table>"
  end

  test "une description avec une vidéo brute : l'éditeur la reprend, son HTML source porte un jeton à la place" do
    l = liste("Printemps", description: %(<p>x</p><video src="https://exemple.org/v.mp4"></video>))
    edit = read(l.id)["edit"]
    assert_equal true, edit["description_editable"]
    assert_includes edit["description_source_html"], %(genre="video")
    assert_not_includes edit["description_source_html"], "exemple.org"
  end
end
