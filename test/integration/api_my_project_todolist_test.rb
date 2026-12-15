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
  ORIGINE = "http://www.example.com".freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @projet, @todoset = projet("Verger", membre: true)
    sign_in_as @moi
  end

  def en_coulisse(&) = Current.set(session: nil, user: @autre, &)

  def projet(nom, membre: false, hub: @hub, **attrs)
    en_coulisse do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, **attrs)
      p.project_memberships.create!(user: @moi) if membre
      p.project_memberships.create!(user: @autre)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @autre).root_recording ]
    end
  end

  def liste(titre, parent: @todoset, projet: @projet, description: nil)
    en_coulisse { Todolist.add_to!(parent, creator: @autre, title: titre, description: description) }
  end

  def groupe(titre, liste)
    en_coulisse { Recording.compose!(bucket: @projet, creator: @autre, parent: liste, recordable: TodoGroup.new, title: titre) }
  end

  def tache(conteneur, titre, completed: false, projet: @projet)
    en_coulisse do
      rec = Recording.compose!(bucket: projet, creator: @autre, parent: conteneur, recordable: Todo.new, title: titre)
      rec.recordable.complete!(by: @autre) if completed
      rec
    end
  end

  def lire(liste_id, projet_id = @projet.id)
    get "/api/v1/my/projects/#{projet_id}/todolists/#{liste_id}"
    assert_response :success
    JSON.parse(response.body)["project_todolist"]
  end

  def ecrire(verbe, chemin, corps, hub: @hub)
    send(verbe, chemin, params: corps.to_json,
                        headers: { "Content-Type" => "application/json", "Origin" => ORIGINE, "X-Hub-Id" => hub.id.to_s })
  end

  def titres(taches) = taches.map { _1["title"] }

  test "membre : la liste, sa description rendue, sa fraction, ses groupes et ses accomplies" do
    printemps = liste("Printemps", description: "<div>Avant <strong>avril</strong>.</div>")
    tache(printemps, "Tailler les pommiers")
    tache(printemps, "Pailler", completed: true)
    semis = groupe("Semis", printemps)
    tache(semis, "Semer les fèves")
    tache(semis, "Arroser", completed: true)

    corps = lire(printemps.id)
    assert_equal({ "id" => @projet.id, "name" => "Verger", "hub_id" => @hub.id, "archived" => false, "read_only" => false, "collectif" => false, "writable" => true }, corps["projet"])
    assert_equal @todoset.id, corps["todoset"]["id"]
    l = corps["liste"]
    assert_equal [ printemps.id, "Printemps", "active" ], l.values_at("id", "title", "status")
    assert_includes l["description_html"], "<strong>avril</strong>"
    assert_equal [ "Tailler les pommiers" ], titres(l["taches"])
    assert_equal [ [ "Semis", [ "Semer les fèves" ] ] ], l["groupes"].map { [ _1["title"], titres(_1["taches"]) ] }
    assert_equal [ "Pailler", "Arroser" ], titres(l["terminees"])
    assert_equal({ "done" => 2, "total" => 4 }, corps["fraction"])
    assert_equal [], corps["commentaires"]
    assert corps["edit"]["description_editable"]
    assert_includes corps["edit"]["description_source_html"], "avril"
  end

  test "créer une liste, la renommer, la décrire, l'archiver : les portes existantes" do
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todolists", { title: "Été", description: "<div>Les fruits rouges.</div>" }
    assert_response :created
    # La forme que lit l'écran « Nouvelle liste » pour poser le focus.
    id = JSON.parse(response.body).dig("recording", "id")
    assert id, response.body
    assert_equal "Été", lire(id)["liste"]["title"]

    ecrire :patch, "/api/v1/todolists/#{id}", { title: "Été 2027", description: "<div>Cassis et groseilles.</div>" }
    assert_response :success
    corps = lire(id)
    assert_equal "Été 2027", corps["liste"]["title"]
    assert_includes corps["liste"]["description_html"], "Cassis"

    ecrire :post, "/api/v1/recordings/#{id}/archive", {}
    assert_response :success
    assert_equal "archived", lire(id)["liste"]["status"]
  end

  test "la liste système des tâches libres, une liste à la corbeille, une liste d'un autre projet : introuvables" do
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Jetée" }
    assert_response :created
    libre = @todoset.loose_todolist
    assert libre
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{libre.id}"
    assert_response :not_found

    jetee = liste("Jetée")
    en_coulisse { jetee.trash! }
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{jetee.id}"
    assert_response :not_found

    voisin, todoset_voisin = projet("Potager", membre: true)
    ailleurs = liste("Ailleurs", parent: todoset_voisin, projet: voisin)
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{ailleurs.id}"
    assert_response :not_found
    assert_equal "Ailleurs", lire(ailleurs.id, voisin.id)["liste"]["title"]
  end

  test "projet sur invitation dont je ne suis pas membre : lecture seule, sans édition, écriture refusée" do
    ferme, todoset = projet("Pépinière", access: "invite_only")
    l = liste("Boutures", parent: todoset, projet: ferme)

    corps = lire(l.id, ferme.id)
    assert corps["projet"]["read_only"]
    assert_not corps["projet"]["writable"]
    assert_nil corps["edit"]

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
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    projet_ailleurs, todoset = projet("Ailleurs", hub: ailleurs, membre: true, access: "all_access")
    l = liste("Là-bas", parent: todoset, projet: projet_ailleurs)
    get "/api/v1/my/projects/#{projet_ailleurs.id}/todolists/#{l.id}"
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
    assert_difference -> { RecordingVisit.where(user: @moi, recording: l).count }, 1 do
      lire(l.id)
    end
  end

  test "un jeton sans le scope projecto est refusé ; sans session : 401" do
    l = liste("Printemps")
    delete session_path
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{l.id}"
    assert_response :unauthorized
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "Planto seul", scopes: %w[planto])
    get "/api/v1/my/projects/#{@projet.id}/todolists/#{l.id}", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  def blob_png(nom)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: nom, content_type: "image/png")
  end

  def envoi_direct(octets: "carte du verger", user: @moi)
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: "carte.txt", byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "la description d'une liste garde ses fichiers : reprise dans l'éditeur, fichier neuf pris, étranger retiré" do
    gardee = blob_png("plan.png")
    etrangere = blob_png("autre.png")
    l = liste("Printemps", description: %(<p>Le plan</p><action-text-attachment sgid="#{gardee.attachable_sgid}"></action-text-attachment>))

    edit = lire(l.id)["edit"]
    assert edit["description_editable"]
    assert_equal 1, Nokogiri::HTML5.fragment(edit["description_source_html"]).css("action-text-attachment[sgid]").size

    corps = edit["description_source_html"] +
            %(<action-text-attachment signed-id="#{envoi_direct}"></action-text-attachment>) +
            %(<action-text-attachment sgid="#{etrangere.attachable_sgid}"></action-text-attachment>)
    ecrire(:patch, "/api/v1/todolists/#{l.id}", { description: corps })
    assert_response :success
    assert_equal %w[plan.png carte.txt], l.recordable.reload.description.body.attachments.map { _1.attachable.filename.to_s }

    ecrire(:patch, "/api/v1/todolists/#{l.id}", { description: %(<p>x</p><action-text-attachment signed-id="#{envoi_direct(user: @autre)}"></action-text-attachment>) })
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH /todolists/{id} : une description avec une vidéo brute s'édite, la vidéo ressort intacte" do
    video = %(<video src="https://exemple.org/v.mp4"></video>)
    l = liste("Printemps", description: "<p>Avant</p>")
    ActionText::RichText.where(record: l.recordable, name: "description").update_all(body: %(<p>Avant</p>#{video}))
    edit = lire(l.id)["edit"]
    assert edit["description_editable"]
    assert_includes edit["description_source_html"], "<bloc-garde"
    assert_not_includes edit["description_source_html"], "<video"
    ecrire :patch, "/api/v1/todolists/#{l.id}", { title: "Été", description: edit["description_source_html"].sub("Avant", "Après") }
    assert_response :success
    assert_equal "Été", l.reload.title
    assert_includes l.recordable.reload.description.body.to_html, "Après"
    assert_includes l.recordable.description.body.to_html, video

    # Le bloc brut STOCKÉ revient (client Bearer qui a relu le corps), une seule fois ; une autre vidéo brute jamais.
    autre = %(<video src="https://exemple.org/autre.mp4"></video>)
    ecrire :patch, "/api/v1/todolists/#{l.id}", { description: %(<p>Neuf</p>#{video}#{video}#{autre}) }
    assert_response :success
    corps = l.recordable.reload.description.body.to_html
    assert_equal 1, corps.scan(video).size, "le bloc stocké brut reste, une seule fois"
    assert_not_includes corps, "autre.mp4", "une vidéo brute du client n'est jamais écrite"
  end

  def en_bearer(verbe, chemin, params)
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "projets", scopes: %w[projecto])
    delete session_path
    send(verbe, "/api/v1#{chemin}", params: params, as: :json, headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s })
  end

  test "PATCH /todolists/{id} par jeton Bearer : sgid étranger retiré, fichier réservé dans un autre hub refusé" do
    etrangere = blob_png("autre.png")
    l = liste("Printemps")
    en_bearer(:patch, "/todolists/#{l.id}", description: %(<p>x</p><action-text-attachment sgid="#{etrangere.attachable_sgid}"></action-text-attachment>))
    assert_response :success
    assert_equal 0, l.recordable.reload.description.body.attachments.size

    blob = ApiDirectUpload.reserve!(user: @moi, hub: hubs(:catalunya), filename: "ailleurs.txt", byte_size: 3,
                                    checksum: OpenSSL::Digest::MD5.base64digest("abc"), content_type: "text/plain")
    blob.upload(StringIO.new("abc"))
    en_bearer(:patch, "/todolists/#{l.id}", description: %(<p>y</p><action-text-attachment signed-id="#{blob.signed_id}"></action-text-attachment>))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code")
  end

  test "POST /todosets/{id}/todolists : la description passe par la même porte, un sgid étranger est retiré" do
    etrangere = blob_png("autre.png")
    ecrire(:post, "/api/v1/todosets/#{@todoset.id}/todolists", { title: "Été", description: %(<p>Plan</p><action-text-attachment sgid="#{etrangere.attachable_sgid}"></action-text-attachment><action-text-attachment signed-id="#{envoi_direct}"></action-text-attachment>) })
    assert_response :created
    creee = Recording.find_by!(recordable_type: "Todolist", title: "Été")
    assert_equal %w[carte.txt], creee.recordable.description.body.attachments.map { _1.attachable.filename.to_s }
  end

  test "une description avec un tableau : l'éditeur la reprend et son HTML source garde le tableau" do
    l = liste("Printemps", description: "<table><tr><td>Pommier</td></tr></table>")
    edit = lire(l.id)["edit"]
    assert edit["description_editable"]
    assert_includes edit["description_source_html"], "<table>"
  end

  test "une description avec une vidéo brute : l'éditeur la reprend, son HTML source porte un jeton à la place" do
    l = liste("Printemps", description: %(<p>x</p><video src="https://exemple.org/v.mp4"></video>))
    edit = lire(l.id)["edit"]
    assert_equal true, edit["description_editable"]
    assert_includes edit["description_source_html"], %(genre="video")
    assert_not_includes edit["description_source_html"], "exemple.org"
  end
end
