require "test_helper"

# v2, l'onglet « Messages » d'un projet (GET /api/v1/my/projects/:id/messages).
# Ce que ce banc gèle :
# - le membre lit le tableau : catégories, titre, auteur, date, extrait,
#   nombre de commentaires, épinglés d'abord, puis du plus récent au plus ancien ;
# - le projet se résout dans SON hub, sans X-Hub-Id, s'il est l'un des miens ;
# - un projet sur invitation dont je ne suis pas se LIT en lecture seule (comme
#   l'écran v1), une session Academy fermée est refusée (404) ;
# - un projet archivé garde « Nouveau message », comme en v1 ; un projet d'un
#   autre hub, un gabarit, 404 ;
# - « Continuer la rédaction » : mes brouillons de ce tableau, jamais ceux d'un autre ;
# - plusieurs tableaux : tous listés, `table` choisit parmi eux ;
# - sans session, 401 ; un jeton sans `projecto`, 403.
class ApiMyProjectMessagesTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def project(name, members: [ @me ], hub: @hub, creator: @other_one, **attrs)
    Current.set(user: creator, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: creator, access: "invite_only", **attrs)
      ([ creator ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @table = p.install_tool!(kind: "message_board", creator: creator).root_recording
      p
    end
  end

  def poster(project, title, body: "Rendez-vous samedi au verger.", author: @other_one, category: nil, il_y_a: 0)
    Current.set(user: author, hub: project.hub) do
      table = Recording.where(bucket: project, recordable_type: "MessageBoard").order(:id).first!
      r = Recording.compose!(bucket: project, creator: author, parent: table, recordable: Message.new, title: title)
      r.recordable.update!(body: body)
      r.recordable.categorize!(category) if category
      r.update_columns(created_at: il_y_a.days.ago)
      r
    end
  end

  def comment(message, text = "Merci !")
    Current.set(user: @other_one, hub: message.bucket.hub) do
      Recording.compose!(bucket: message.bucket, creator: @other_one, parent: message, recordable: Comment.new(body: text))
    end
  end

  def read(project)
    get "/api/v1/my/projects/#{project.id}/messages"
    assert_response :success
    JSON.parse(response.body)["project_messages"]
  end

  test "un membre lit le tableau : catégorie, auteur, extrait, commentaires, épinglés en tête" do
    orchard = project("Verger")
    MessageCategory.seed_defaults!(orchard)
    announcement = MessageCategory.where(bucket: orchard).ordered.first
    former = poster(orchard, "Ancien", il_y_a: 5)
    recent = poster(orchard, "Récent", category: announcement, il_y_a: 1)
    comment(recent)
    comment(recent, "Je viens.")
    pinned = poster(orchard, "Épinglé", il_y_a: 10)
    Current.set(user: @other_one, hub: @hub) { pinned.recordable.pin!(actor: @other_one) }

    body = read(orchard)
    assert_equal orchard.name, body.dig("project", "name")
    assert body.dig("project", "writable")
    assert_equal @table.id, body.dig("table", "id")
    assert_equal [ pinned.id, recent.id, former.id ], body["messages"].map { _1["id"] }
    row = body["messages"].find { _1["id"] == recent.id }
    assert_equal announcement.label, row.dig("category", "label")
    assert_equal announcement.id, row.dig("category", "id")
    assert_equal @other_one.display_name, row.dig("author", "name")
    assert_equal "Rendez-vous samedi au verger.", row["excerpt"]
    assert_equal 2, row["comments"]
    assert_not row["read"]
    assert body["messages"].first["pinned"]
    assert_includes body["categories"].map { _1["id"] }, announcement.id
  end

  test "le projet se résout dans son hub, sans X-Hub-Id, s'il est l'un des miens" do
    elsewhere = hubs(:catalunya)
    assert @me.memberships.exists?(hub: elsewhere)
    p = project("Huerta", hub: elsewhere)
    poster(p, "Hola")
    body = read(p)
    assert_equal elsewhere.id, body.dig("project", "hub_id")
    assert_equal [ "Hola" ], body["messages"].map { _1["title"] }
  end

  test "projet sur invitation dont je ne suis pas : lecture seule, comme l'écran v1" do
    p = project("Standard fermé", members: [])
    poster(p, "Compte rendu")
    body = read(p)
    assert_not body.dig("project", "writable"), "lu sans être écrit : pas de « Nouveau message »"
    assert_equal [ "Compte rendu" ], body["messages"].map { _1["title"] }
  end

  test "session Academy sur invitation dont je ne suis pas : refusée" do
    p = project("Session fermée", members: [], kind: "academy")
    poster(p, "Coordination")
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
    assert_not_includes response.body, "Coordination"
  end

  test "projet archivé : lisible, et toujours écrivable comme en v1 (seul le chat se fige)" do
    p = project("Ancien chantier")
    p.update_columns(status: "archived")
    body = read(p)
    assert body.dig("project", "archived")
    assert body.dig("project", "writable")
  end

  test "un gabarit : 404" do
    p = project("Gabarit")
    p.update_columns(is_template: true)
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
  end

  def draft_invoice(author, table, title, il_y_a: 0, publish_at: nil)
    d = Draft.create!(user: author, hub: table.bucket.hub, kind: "message", title: title,
                      body: "Texte de #{title}", message_board_recording: table, publish_at: publish_at)
    d.update_columns(updated_at: il_y_a.days.ago)
    d
  end

  test "Continuer la rédaction : mes brouillons de ce tableau, le plus récent d'abord, jamais ceux d'un autre" do
    p = project("Verger")
    former = draft_invoice(@me, @table, "Ancien jet", il_y_a: 3)
    program = draft_invoice(@me, @table, "Programmé", publish_at: 2.days.from_now)
    draft_invoice(@other_one, @table, "Celui de Julie")
    body = read(p)
    assert_equal [ program.id, former.id ], body["drafts"].map { _1["id"] }
    assert_not_includes response.body, "Celui de Julie"
    row = body["drafts"].first
    assert_equal "Programmé", row["title"]
    assert row["publish_at"]
    assert_equal "Texte de Programmé", row["excerpt"]
  end

  test "deux tableaux : tous listés, le premier par défaut, `tableau` choisit, un autre id répond 404" do
    p = project("Verger")
    first = @table
    second = Current.set(user: @other_one, hub: @hub) { p.install_tool!(kind: "message_board", name: "Annonces", creator: @other_one).root_recording }
    poster(p, "Sur le premier")
    Current.set(user: @other_one, hub: @hub) do
      r = Recording.compose!(bucket: p, creator: @other_one, parent: second, recordable: Message.new, title: "Sur le second")
      r.recordable.update!(body: "Bonjour")
    end
    body = read(p)
    assert_equal [ first.id, second.id ], body["tables"].map { _1["id"] }
    assert_equal first.id, body.dig("table", "id")
    assert_equal [ "Sur le premier" ], body["messages"].map { _1["title"] }

    get "/api/v1/my/projects/#{p.id}/messages", params: { board: second.id }
    body = JSON.parse(response.body)["project_messages"]
    assert_equal second.id, body.dig("table", "id")
    assert_equal [ "Sur le second" ], body["messages"].map { _1["title"] }

    other = project("Ailleurs")
    get "/api/v1/my/projects/#{p.id}/messages", params: { board: Recording.find_by!(bucket: other, recordable_type: "MessageBoard").id }
    assert_response :not_found
  end

  test "un jeton Bearer sans le scope projecto : 403" do
    p = project("Verger")
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/#{p.id}/messages", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "projet d'un hub dont je ne suis pas membre : 404, même avec son X-Hub-Id" do
    elsewhere = hubs(:catalunya)
    elsewhere.memberships.find_or_create_by!(user: @other_one) { _1.role = "admin" }
    p = project("Secret", hub: elsewhere, members: [])
    poster(p, "Confidentiel")
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
    get "/api/v1/my/projects/#{p.id}/messages", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Confidentiel"
  end

  test "un projet à la corbeille : 404" do
    p = project("Jeté")
    p.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
  end

  test "sans tableau de messages : liste vide, sans catégorie" do
    p = Current.set(user: @other_one, hub: @hub) do
      Project.create!(hub: @hub, name: "Sans outil", kind: "circle", creator: @other_one, access: "all_access")
    end
    body = read(p)
    assert_nil body["table"]
    assert_empty body["messages"]
    assert_empty body["categories"]
  end

  test "un message mis à la corbeille ne remonte pas" do
    p = project("Verger")
    discarded = poster(p, "Brouillon jeté")
    discarded.update_columns(status: "trashed")
    assert_empty read(p)["messages"]
  end

  test "sans session : 401" do
    p = project("Verger")
    reset! # une nouvelle session de test, sans cookie
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :unauthorized
  end

  test "Nouveau message : la porte pose le hub du tableau puis ouvre la rédaction v1" do
    p = project("Huerta", hub: hubs(:catalunya))
    get "/open/new_message/#{@table.id}"
    assert_redirected_to "/message_boards/#{@table.id}/messages/new"
    assert_equal p.hub_id, session[:hub_id]
    message = poster(p, "Pas un tableau")
    get "/open/new_message/#{message.id}"
    assert_response :not_found
  end

  test "Nouveau message : 404 pour un tableau en lecture seule, d'un autre hub, ou jeté" do
    project("Lu seulement", members: [])
    get "/open/new_message/#{@table.id}"
    assert_response :not_found

    elsewhere = hubs(:catalunya)
    project("Huerta", hub: elsewhere)
    foreign = @table
    memberships(:one_catalunya).delete
    get "/open/new_message/#{foreign.id}"
    assert_response :not_found

    project("Verger")
    @table.update_columns(status: "trashed")
    get "/open/new_message/#{@table.id}"
    assert_response :not_found
  end

  test "Continuer la rédaction : la porte pose le hub du brouillon, jamais celui d'un autre" do
    project("Huerta", hub: hubs(:catalunya))
    mine = draft_invoice(@me, @table, "Le mien")
    own = draft_invoice(@other_one, @table, "Le sien")
    get "/open/draft/#{mine.id}"
    assert_redirected_to "/drafts/#{mine.id}/edit"
    assert_equal hubs(:catalunya).id, session[:hub_id]
    get "/open/draft/#{own.id}"
    assert_response :not_found
  end

  # ── Racines d'outil, 1/3 : « Trier par… » et « Filtrer… » du tableau (v1 message_boards#show) ──

  def read_with(project, **params)
    get "/api/v1/my/projects/#{project.id}/messages", params: params
    assert_response :success
    JSON.parse(response.body)["project_messages"]["messages"]
  end

  test "tri : le plus récent par défaut, `latest_comment` remonte le fil vivant, `alpha` ignore casse et accents ; un tri inconnu retombe sur le défaut" do
    orchard = project("Verger")
    mars = poster(orchard, "Compte-rendu de mars", il_y_a: 30)
    note = poster(orchard, "Note de service", il_y_a: 1)
    comment(mars, "Toujours d'actualité ?")
    assert_equal [ note.id, mars.id ], read_with(orchard).map { _1["id"] }
    assert_equal [ mars.id, note.id ], read_with(orchard, sort: "latest_comment").map { _1["id"] }, "le vieux message vient d'être commenté : il est vivant"
    assert_equal [ note.id, mars.id ], read_with(orchard, sort: "n-importe-quoi").map { _1["id"] }

    zebre = poster(orchard, "Zèbre", il_y_a: 3)
    emondage = poster(orchard, "Émondage", il_y_a: 4)
    workshop = poster(orchard, "atelier taille", il_y_a: 5)
    alpha = read_with(orchard, sort: "alpha").map { _1["id"] }
    assert_equal [ workshop.id, mars.id, emondage.id, note.id, zebre.id ], alpha, "sans LOWER ni unaccent, « Zèbre » passerait avant « atelier »"
  end

  test "tri : les épinglés restent en tête quel que soit le tri, les autres suivent le tri" do
    orchard = project("Verger")
    a = poster(orchard, "Alpha", il_y_a: 5)
    z = poster(orchard, "Zèbre", il_y_a: 1)
    pinned = poster(orchard, "Épinglé tardif", il_y_a: 9)
    Current.set(user: @other_one, hub: @hub) { pinned.recordable.pin!(actor: @other_one) }
    assert_equal [ pinned.id, a.id, z.id ], read_with(orchard, sort: "alpha").map { _1["id"] }
    assert_equal [ pinned.id, z.id, a.id ], read_with(orchard).map { _1["id"] }
  end

  test "q : le titre ET le corps, accents ignorés, épinglés compris ; un texte vide ne filtre rien" do
    orchard = project("Verger")
    weather = poster(orchard, "Point météo", body: "Trois semaines sans pluie")
    paillage = poster(orchard, "Commande de paillage", body: "Vingt mètres cubes")
    pinned = poster(orchard, "Règles du chantier", body: "Le météo-sensible passe avant")
    Current.set(user: @other_one, hub: @hub) { pinned.recordable.pin!(actor: @other_one) }
    assert_equal [ pinned.id, weather.id ], read_with(orchard, q: "meteo").map { _1["id"] }, "personne ne tape les accents ; l'épinglé qui correspond reste en tête"
    assert_equal [ paillage.id ], read_with(orchard, q: "mètres cubes").map { _1["id"] }, "une phrase du corps"
    assert_empty read_with(orchard, q: "introuvable")
    assert_equal 3, read_with(orchard, q: "   ").size
    assert_equal 3, read_with(orchard, q: [ "x" ]).size, "un q forgé en tableau est ignoré : pas de 500, pas de filtre"
  end

  test "q et tri se composent, et ne sortent jamais du tableau demandé ni du projet" do
    orchard = project("Verger")
    poster(orchard, "Zèbre", body: "atelier")
    workshop = poster(orchard, "atelier", il_y_a: 2)
    elsewhere = project("Autre")
    poster(elsewhere, "atelier d'ailleurs")
    zebre = Recording.find_by!(bucket: orchard, title: "Zèbre")
    assert_equal [ workshop.id, zebre.id ], read_with(orchard, q: "atelier", sort: "alpha").map { _1["id"] }, "« atelier » (titre) puis « Zèbre » (corps), filtré ET trié"
    assert_not_includes read_with(orchard, q: "atelier").map { _1["title"] }, "atelier d'ailleurs", "le message d'un autre projet ne remonte jamais"
  end
end
