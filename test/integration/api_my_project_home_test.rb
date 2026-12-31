require "test_helper"

# v2, la page d'accueil d'un projet (GET /api/v1/my/projects/:id/home).
# Ce que ce banc gèle :
# - l'en-tête : nom, description, type, archivé, lecture seule, mode d'accès ;
# - les outils dans l'ordre des onglets v1, avec leur nom réglé, leur racine et
#   un aperçu (derniers messages, listes pas terminées, derniers documents) ;
#   un outil éteint ne remonte pas ; un lien externe porte son adresse ;
# - « Mis en avant » et les personnes du projet (sans Nova) ;
# - le projet se résout dans SON hub, sans X-Hub-Id, s'il est l'un des miens ;
# - un projet sur invitation dont je ne suis pas se LIT en lecture seule ; une
#   session Academy fermée, un gabarit, la corbeille, un autre hub : 404 ;
# - sans session, 401 ; un jeton sans `projecto`, 403.
class ApiMyProjectHomeTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def projet(name, membres: [ @me ], hub: @hub, createur: @other_one, outils: %w[message_board todoset vault], **attrs)
    Current.set(user: createur, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: createur, access: "invite_only", **attrs)
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      outils.each { |k| p.install_tool!(kind: k, creator: createur) unless p.tools.exists?(kind: k) }
      p
    end
  end

  def racine(project, type) = Recording.find_by!(bucket: project, recordable_type: type)

  def composer(project, parent, recordable, title, il_y_a: 0)
    Current.set(user: @other_one, hub: project.hub) do
      r = Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: recordable, title: title)
      r.update_columns(created_at: il_y_a.days.ago, updated_at: il_y_a.days.ago)
      r
    end
  end

  def read(project)
    get "/api/v1/my/projects/#{project.id}/home"
    assert_response :success
    JSON.parse(response.body)["project_home"]
  end

  def outil(body, kind) = body["outils"].find { _1["kind"] == kind }

  test "un membre lit l'en-tête, les outils dans l'ordre des onglets et leurs aperçus" do
    p = projet("Verger des Sources", access: "all_access")
    Current.set(user: @other_one, hub: @hub) { p.update!(description: "Plantation participative au printemps.") }
    table = racine(p, "MessageBoard")
    %w[Premier Deuxième Troisième Quatrième].each_with_index { |t, i| composer(p, table, Message.new, t, il_y_a: 10 - i) }
    todoset = racine(p, "Todoset")
    list = composer(p, todoset, Todolist.new, "Plantation")
    composer(p, list, Todo.new, "Creuser").recordable.update!(completed: true)
    composer(p, list, Todo.new, "Pailler")
    finished = composer(p, todoset, Todolist.new, "Achats")
    composer(p, finished, Todo.new, "Pelles").recordable.update!(completed: true)
    vault = racine(p, "Vault")
    composer(p, vault, Document.new, "Plan de plantation")

    body = read(p)
    project = body["projet"]
    assert_equal "Verger des Sources", project["name"]
    assert_equal "Plantation participative au printemps.", project["description"]
    assert_equal "all_access", project["access"]
    assert_not project["read_only"]
    assert_not project["archived"]

    expected = p.tab_tools(@hub).map(&:kind)
    assert_equal expected, body["outils"].map { _1["kind"] } & expected, "l'ordre des onglets v1"
    messages = outil(body, "message_board")
    assert_equal table.id, messages["racine"]
    assert_equal %w[Quatrième Troisième Deuxième], messages["apercu"].map { _1["title"] }
    tasks = outil(body, "todoset")
    assert_equal [ { "id" => list.id, "title" => "Plantation", "faites" => 1, "total" => 2 } ], tasks["apercu"]
    assert_equal [ "Plan de plantation" ], outil(body, "vault")["apercu"].map { _1["title"] }
    assert_includes body["membres"].map { _1["id"] }, @me.id
  end

  test "l'ouverture par un membre compte comme une visite ; pas pour un lecteur" do
    p = projet("Verger")
    assert_difference -> { ProjectVisit.where(user: @me, project: p).count }, 1 do
      read(p)
    end
    closed = projet("Fermé", membres: [])
    assert_no_difference -> { ProjectVisit.where(user: @me).count } do
      read(closed)
    end
  end

  test "un outil éteint ne remonte pas ; un lien externe porte son adresse et son nom" do
    p = projet("Verger")
    Current.set(user: @other_one, hub: @hub) do
      p.tools.find_by!(kind: "vault").update!(enabled: false)
      p.install_tool!(kind: "external_link", creator: @other_one, name: "Carte du terrain", url: "https://exemple.org/carte")
    end
    body = read(p)
    assert_nil outil(body, "vault")
    link = outil(body, "external_link")
    assert_equal "https://exemple.org/carte", link["url"]
    assert_equal "Carte du terrain", link["name"]
    assert_nil link["racine"]
  end

  test "Mis en avant et les personnes du projet" do
    p = projet("Verger")
    message = composer(p, racine(p, "MessageBoard"), Message.new, "Règles du chantier")
    Current.set(user: @other_one, hub: @hub) { message.spotlight!(by: @other_one) }
    body = read(p)
    assert_equal [ message.id ], body["mis_en_avant"].map { _1["id"] }
    assert_equal "Règles du chantier", body["mis_en_avant"].first["title"]
    assert_equal [ @me.id, @other_one.id ].sort, body["membres"].map { _1["id"] }.sort
  end

  test "le projet se résout dans son hub, sans X-Hub-Id, s'il est l'un des miens" do
    elsewhere = hubs(:catalunya)
    assert @me.memberships.exists?(hub: elsewhere)
    p = projet("Huerta", hub: elsewhere)
    assert_equal elsewhere.id, read(p).dig("projet", "hub_id")
  end

  test "projet sur invitation dont je ne suis pas : lecture seule, comme l'écran v1" do
    p = projet("Standard fermé", membres: [])
    body = read(p)
    assert body.dig("projet", "read_only")
    assert_equal "invite_only", body.dig("projet", "access")
  end

  test "projet archivé : lisible, pastille archivé, toujours écrivable comme en v1" do
    p = projet("Ancien chantier")
    p.update_columns(status: "archived")
    body = read(p)
    assert body.dig("projet", "archived")
    assert_not body.dig("projet", "read_only")
  end

  test "session Academy fermée, gabarit, corbeille : 404" do
    academy = projet("Session fermée", membres: [], kind: "academy")
    template = projet("Gabarit")
    template.update_columns(is_template: true)
    discarded = projet("Jeté")
    discarded.update_columns(status: "trashed")
    [ academy, template, discarded ].each do |p|
      get "/api/v1/my/projects/#{p.id}/home"
      assert_response :not_found, p.name
      assert_not_includes response.body, p.name
    end
  end

  test "projet d'un hub dont je ne suis pas membre : 404, même avec son X-Hub-Id" do
    elsewhere = hubs(:catalunya)
    elsewhere.memberships.find_or_create_by!(user: @other_one) { _1.role = "admin" }
    p = projet("Secret", hub: elsewhere, membres: [])
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{p.id}/home"
    assert_response :not_found
    get "/api/v1/my/projects/#{p.id}/home", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Secret"
  end

  test "seuls les outils-onglets : ni calendrier ni chat" do
    p = projet("Verger", outils: %w[message_board schedule campfire])
    Current.set(user: @other_one, hub: @hub) { p.tools.where(kind: %w[schedule campfire]).update_all(enabled: true) }
    kinds = read(p)["outils"].map { _1["kind"] }
    assert_includes kinds, "message_board"
    assert_empty kinds & %w[schedule campfire]
  end

  test "un lien externe qui n'est pas http(s) ne porte pas d'adresse" do
    p = projet("Verger")
    Current.set(user: @other_one, hub: @hub) do
      p.install_tool!(kind: "external_link", creator: @other_one, name: "Piège", url: "https://exemple.org/x")
      p.tools.find_by!(kind: "external_link").update_column(:url, "javascript:alert(1)")
    end
    link = outil(read(p), "external_link")
    assert(link.nil? || link["url"].nil?, "aucune adresse javascript: ne sort")
  end

  test "un élément à la corbeille ou archivé n'est pas dans les aperçus" do
    p = projet("Verger", outils: %w[message_board card_table])
    table = racine(p, "MessageBoard")
    composer(p, table, Message.new, "Visible")
    composer(p, table, Message.new, "Jeté").update_columns(status: "trashed")
    composer(p, table, Message.new, "Rangé").update_columns(status: "archived")
    # La première colonne que l'aperçu montre (même ordre que lui : position,
    # puis création). Un `find_by!` sans ordre rendait la ligne que PostgreSQL
    # lit en premier dans le tas : après un UPDATE, ce pouvait être « Terminé »
    # (position 3), hors des trois colonnes de l'aperçu (#87, NoMethodError sur nil).
    column = racine(p, "CardTable").children.where(recordable_type: "CardColumn").active.order(:position, :created_at).first!
    composer(p, column, Card.new, "Carte vivante")
    composer(p, column, Card.new, "Carte jetée").update_columns(status: "trashed")
    composer(p, column, Card.new, "Carte rangée").update_columns(status: "archived")
    body = read(p)
    assert_equal [ "Visible" ], outil(body, "message_board")["apercu"].map { _1["title"] }
    row = outil(body, "card_table")["apercu"].find { _1["id"] == column.id }
    assert_equal 1, row["total"]
  end

  test "lecture seule : la demande d'accès pré-rédigée vers un membre ; rien pour un membre" do
    closed = projet("Fermé", membres: [])
    request = read(closed).dig("projet", "demande_acces")
    assert_match(/\Amailto:#{Regexp.escape(@other_one.email_address)}\?subject=/, request)
    assert_nil read(projet("Ouvert")).dig("projet", "demande_acces")
  end

  test "un jeton sans projecto sur un id inexistant : 403, pas 404" do
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/0/home", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
  end

  test "un jeton Bearer sans le scope projecto : 403" do
    p = projet("Verger")
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/#{p.id}/home", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "la barre du projet : étoile, appartenance, quitter, modèle" do
    p = projet("Verger", membres: [ @me ])
    p.project_memberships.find_by!(user: @me).update_column(:role, "member") # le rôle par défaut dépend de qui ajoute
    body = read(p)["projet"]
    assert_equal @me.id, body["moi"]
    assert body["membre"]
    assert_not body["etoile"]
    assert body["peut_quitter"], "un membre qui n'est pas le dernier humain peut quitter"
    assert_not body["peut_modele"], "un membre simple n'enregistre pas de modèle (réglage du projet)"
    assert_not body["hq"]

    ProjectMembership.etoiler!(project: p, user: @me, starred: true)
    assert read(p)["projet"]["etoile"]
  end

  test "la barre du projet : l'admin du projet enregistre un modèle, pas sur le QG (un modèle n'a pas de page)" do
    p = projet("Verger", membres: [ @me ])
    p.project_memberships.find_by!(user: @me).update_column(:role, "admin")
    assert read(p)["projet"]["peut_modele"]

    memberships(:one_wallonie).update_column(:role, "admin")
    hq = @hub.ensure_hq!(@other_one)
    body = read(hq)["projet"]
    assert body["hq"]
    assert_not body["peut_modele"], "le QG ne s'enregistre pas en modèle"
  end

  test "la barre du projet : le dernier humain du projet ne le quitte pas, un lecteur non plus" do
    single = Current.set(user: @me, hub: @hub) do
      pr = Project.create!(hub: @hub, name: "Seul", kind: "circle", creator: @me, access: "all_access")
      pr.project_memberships.find_or_create_by!(user: @me)
      pr
    end
    assert_not read(single)["projet"]["peut_quitter"]

    reader = projet("Fermé aux autres", membres: [])
    reader.update!(access: "all_access")
    body = read(reader)["projet"]
    assert_not body["membre"]
    assert_not body["peut_quitter"]
    assert_not body["etoile"]
  end

  test "le ··· de la v1 : partage Nova, et pour un projet design les liens vers les outils déplacés" do
    p = projet("Verger", membres: [ @me ])
    body = read(p)["projet"]
    assert_equal false, body["nova_partage"]
    assert_equal false, body["design"]
    assert_nil body["conception_url"]
    assert_equal [], body["outils_anciens"]
    NovaSharingRule.create!(project: p, shared_by: @other_one)
    assert_equal true, read(p)["projet"]["nova_partage"]

    d = projet("Jardin", membres: [ @me ], outils: [])
    d.update_column(:kind, "design")
    Current.set(user: @other_one, hub: @hub) do
      d.install_tool!(kind: "todoset", creator: @other_one)
      d.install_tool!(kind: "vault", creator: @other_one)
    end
    design = read(d)["projet"]
    assert_equal true, design["design"]
    assert_equal "/projects/#{d.id}/conception", design["conception_url"]
    urls = design["outils_anciens"].map { _1["url"] }
    assert_includes urls, "/todosets/#{racine(d, "Todoset").id}"
    assert_includes urls, "/vaults/#{racine(d, "Vault").id}"
    assert design["outils_anciens"].all? { _1["nom"].end_with?("(ancien)") }
  end

  test "le bouton Chat : salons allumés avec leur non-lu, éteint, ou hub qui n'offre pas le Chat" do
    p = projet("Verger", membres: [ @me ], outils: %w[message_board])
    p.project_memberships.find_by!(user: @me).update_column(:role, "member")
    assert_equal({ "offert" => true, "actif" => false, "peut_gerer" => false, "salons" => [] }, read(p)["chat"])

    channel = Current.set(user: @other_one, hub: @hub) do
      t = p.install_tool!(kind: "campfire", name: "Général", creator: @other_one)
      t.update!(settings: { "auto_subscribe" => false })
      t.root_recording
    end
    channel.recordable.lines.create!(creator: @other_one, body: "Coucou")
    chat = read(p)["chat"]
    assert chat["actif"]
    assert_equal [ { "id" => channel.id, "nom" => "Général", "non_lus" => 1 } ], chat["salons"]

    @hub.update!(disabled_tools: [ "campfire" ])
    assert_equal({ "offert" => false, "actif" => false, "peut_gerer" => false, "salons" => [] }, read(p)["chat"])
  end

  test "la carte Messages : auteur, extrait en texte, commentaires et « lu »" do
    p = projet("Verger")
    table = racine(p, "MessageBoard")
    read = composer(p, table, Message.new(body: "<p>Rendez-vous <strong>9h</strong> au parking.</p>"), "Programme", il_y_a: 2)
    new = composer(p, table, Message.new(body: "<p>Livraison jeudi.</p>"), "Commande", il_y_a: 1)
    Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: p, creator: @me, parent: read, recordable: Comment.new(body: "<p>J'y serai.</p>"))
      Recording.compose!(bucket: p, creator: @me, parent: read, recordable: Comment.new(body: "<p>Moi aussi.</p>"))
      Recording.compose!(bucket: p, creator: @me, parent: read, recordable: Comment.new(body: "<p>Retiré.</p>")).update_columns(status: "trashed")
      Recording.compose!(bucket: p, creator: @me, parent: table, recordable: Message.new(body: "<p>Le mien.</p>"), title: "Le mien")
    end
    read.mark_read!(@me)

    rows = outil(read(p), "message_board")["apercu"].index_by { _1["title"] }
    program = rows.fetch("Programme")
    assert_equal({ "id" => @other_one.id, "name" => @other_one.display_name }, program["author"])
    assert_equal "Rendez-vous 9h au parking.", program["excerpt"]
    assert_equal 2, program["comments_count"], "un commentaire à la corbeille ne compte pas"
    assert program["read"]
    assert_equal 0, rows.fetch("Commande")["comments_count"]
    assert_not rows.fetch("Commande")["read"], "pas de Read : nouveau pour moi"
    assert rows.fetch("Le mien")["read"], "mon propre message n'est jamais nouveau pour moi"
    assert_equal new.created_at.iso8601, rows.fetch("Commande")["created_at"]
  end

  # The React message screen loads the page, then POSTs the read (v1 `MessagesController#show`
  # calls `mark_read!`): the Messages card then drops « nouveau », for me only.
  test "la carte Messages : ouvrir le message depuis l'écran le marque lu, une fois, dans le hub du projet" do
    p = projet("Verger")
    message = composer(p, racine(p, "MessageBoard"), Message.new(body: "<p>Livraison jeudi.</p>"), "Commande")
    assert_not outil(read(p), "message_board")["apercu"].first["read"]

    # A hub where the message does not live finds nothing to mark.
    post "/api/v1/recordings/#{message.id}/read", headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => hubs(:catalunya).id.to_s }
    assert_response :not_found
    assert_not Read.exists?(recording: message)

    2.times do
      get "/api/v1/my/projects/#{p.id}/messages/#{message.id}"
      assert_response :success
      post "/api/v1/recordings/#{message.id}/read", headers: { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
      assert_response :no_content
    end
    assert_equal [ @me.id ], Read.where(recording: message).pluck(:user_id), "idempotent: one row, mine"
    assert outil(read(p), "message_board")["apercu"].first["read"]
  end

  test "la carte Messages : un message jeté, archivé ou d'un autre projet n'y paraît jamais" do
    p = projet("Verger")
    table = racine(p, "MessageBoard")
    composer(p, table, Message.new(body: "<p>Public.</p>"), "Visible")
    composer(p, table, Message.new(body: "<p>Contenu jeté.</p>"), "Jeté").update_columns(status: "trashed")
    composer(p, table, Message.new(body: "<p>Contenu rangé.</p>"), "Rangé").update_columns(status: "archived")
    elsewhere = projet("Fermé", membres: [])
    composer(elsewhere, racine(elsewhere, "MessageBoard"), Message.new(body: "<p>Secret du projet fermé.</p>"), "Secret")

    get "/api/v1/my/projects/#{p.id}/home"
    assert_response :success
    assert_equal [ "Visible" ], outil(JSON.parse(response.body)["project_home"], "message_board")["apercu"].map { _1["title"] }
    %w[Jeté Rangé Secret].each { |t| assert_not_includes response.body, t }
    [ "Contenu jeté", "Contenu rangé", "Secret du projet fermé" ].each { |t| assert_not_includes response.body, t }
  end

  test "« Pour toi » : seulement MES tâches non faites de cet outil, la plus pressée d'abord" do
    p = projet("Verger", membres: [ @me ])
    todoset = racine(p, "Todoset")
    list = composer(p, todoset, Todolist.new, "Plantation")
    group = composer(p, list, TodoGroup.new, "Haies")
    at_me = ->(r) { TodoAssignment.create!(todo: r.recordable, user: @me, assigner: @other_one) && r }
    overdue = at_me.(composer(p, group, Todo.new(due_on: Date.yesterday), "Confirmer les outils"))
    at_me.(composer(p, list, Todo.new, "Pailler"))
    tomorrow = at_me.(composer(p, list, Todo.new(due_on: Date.tomorrow), "Arroser"))
    at_me.(composer(p, list, Todo.new(due_on: 2.days.from_now.to_date), "Quatrième"))
    at_me.(composer(p, list, Todo.new(completed: true), "Déjà fait"))
    at_me.(composer(p, list, Todo.new, "Jetée")).update_columns(status: "trashed")
    other = composer(p, list, Todo.new(due_on: Date.yesterday), "Pour quelqu'un d'autre")
    TodoAssignment.create!(todo: other.recordable, user: @other_one, assigner: @other_one)
    composer(p, list, Todo.new(due_on: Date.yesterday), "Sans personne")
    elsewhere = projet("Autre chantier", membres: [ @me ])
    at_me.(composer(elsewhere, composer(elsewhere, racine(elsewhere, "Todoset"), Todolist.new, "Ailleurs"), Todo.new, "Tâche d'ailleurs"))

    for_me = outil(read(p), "todoset")["for_me"]
    assert_equal [ "Confirmer les outils", "Arroser", "Quatrième" ], for_me.map { _1["title"] }, "trois au plus, par échéance, les non datées en dernier"
    assert_equal Date.yesterday.iso8601, for_me.first["due_on"]
    assert_equal overdue.id, for_me.first["id"]

    # Les datées faites, ma tâche sans date remonte.
    [ overdue, tomorrow ].each { _1.recordable.update!(completed: true) }
    titles = outil(read(p), "todoset")["for_me"].map { _1["title"] }
    assert_equal [ "Quatrième", "Pailler" ], titles
    assert_nil outil(read(p), "todoset")["for_me"].last["due_on"]
    assert_not_includes titles, "Tâche d'ailleurs"
    assert_nil outil(read(p), "message_board")["for_me"], "« Pour toi » n'existe que sur un outil Tâches"

    # A to-do of mine in a trashed list, or in a group of it, is no longer there.
    discarded = composer(p, todoset, Todolist.new, "Liste jetée")
    at_me.(composer(p, discarded, Todo.new(due_on: 3.days.ago.to_date), "Dans la liste jetée"))
    at_me.(composer(p, composer(p, discarded, TodoGroup.new, "Groupe"), Todo.new(due_on: 3.days.ago.to_date), "Dans son groupe"))
    discarded.update_columns(status: "trashed")
    titles = outil(read(p), "todoset")["for_me"].map { _1["title"] }
    assert_not_includes titles, "Dans la liste jetée"
    assert_not_includes titles, "Dans son groupe"
  end

  test "la carte Documents : modifié par, nature du fichier, nombre d'éléments d'un dossier" do
    p = projet("Verger")
    vault = racine(p, "Vault")
    doc = composer(p, vault, Document.new, "Plan de plantation", il_y_a: 1)
    Current.set(user: @me, hub: @hub) { doc.record_event!(actor: @me, action: "updated") }
    folder = composer(p, vault, Vault.new, "Communication", il_y_a: 2)
    composer(p, folder, Document.new, "Affiche")
    composer(p, folder, Document.new, "Flyer")
    composer(p, folder, Document.new, "Jeté").update_columns(status: "trashed")
    folder.update_columns(updated_at: 2.days.ago)
    pdf = Current.set(user: @other_one, hub: @hub) do
      u = Upload.new
      u.file.attach(io: StringIO.new("%PDF-1.4"), filename: "plants.pdf", content_type: "application/pdf")
      r = Recording.compose!(bucket: p, creator: @other_one, parent: vault, recordable: u, title: "Liste des plants")
      r.update_columns(updated_at: 3.days.ago)
      r
    end

    rows = outil(read(p), "vault")["apercu"].index_by { _1["id"] }
    assert_equal @me.display_name, rows.fetch(doc.id)["edited_by"], "le dernier à l'avoir modifié"
    assert_equal doc.reload.updated_at.iso8601, rows.fetch(doc.id)["updated_at"]
    assert_equal 2, rows.fetch(folder.id)["items_count"]
    assert_equal @other_one.display_name, rows.fetch(folder.id)["edited_by"], "sans événement : son auteur"
    assert_equal "pdf", rows.fetch(pdf.id)["file_kind"]
    assert_nil rows.fetch(doc.id)["file_kind"]
    assert_nil rows.fetch(doc.id)["items_count"]

    # An event filed under another project never names who edited this one.
    elsewhere = projet("Autre chantier", membres: [ @me ])
    Event.create!(bucket: elsewhere, target: pdf, actor: @me, action: "updated")
    assert_equal @other_one.display_name, outil(read(p), "vault")["apercu"].find { _1["id"] == pdf.id }["edited_by"]
  end

  test "les aperçus enrichis ne coûtent pas une requête par ligne" do
    p = projet("Verger")
    table = racine(p, "MessageBoard")
    vault = racine(p, "Vault")
    todoset = racine(p, "Todoset")
    list = composer(p, todoset, Todolist.new, "Liste")
    add = lambda do |t|
      message = composer(p, table, Message.new(body: "<p>#{t}.</p>"), t)
      Current.set(user: @me, hub: @hub) { Recording.compose!(bucket: p, creator: @me, parent: message, recordable: Comment.new(body: "<p>Oui.</p>")) }
      folder = composer(p, vault, Vault.new, "Dossier #{t}")
      composer(p, folder, Document.new, "Dans #{t}")
      file = Current.set(user: @other_one, hub: @hub) do
        u = Upload.new
        u.file.attach(io: StringIO.new("%PDF-1.4"), filename: "#{t}.pdf", content_type: "application/pdf")
        Recording.compose!(bucket: p, creator: @other_one, parent: vault, recordable: u, title: "Fichier #{t}")
      end
      [ folder, file ].each { |r| Current.set(user: @me, hub: @hub) { r.record_event!(actor: @me, action: "updated") } }
      TodoAssignment.create!(todo: composer(p, list, Todo.new, "Tâche #{t}").recordable, user: @me, assigner: @other_one)
    end
    add.("Un")
    read(p)
    one = count_queries { read(p) }
    %w[Deux Trois].each { add.(_1) }
    three = count_queries { read(p) }
    assert_operator three, :<=, one + 2, "#{one} requêtes pour une ligne, #{three} pour trois"
  end

  def count_queries(&)
    n = 0
    counter = ->(*, payload) { n += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    n
  end

  test "sans session : 401" do
    p = projet("Verger")
    reset!
    get "/api/v1/my/projects/#{p.id}/home"
    assert_response :unauthorized
  end
end
