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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @moi
  end

  def projet(nom, membres: [ @moi ], hub: @hub, createur: @autre, outils: %w[message_board todoset vault], **attrs)
    Current.set(user: createur, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: createur, access: "invite_only", **attrs)
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      outils.each { |k| p.install_tool!(kind: k, creator: createur) unless p.tools.exists?(kind: k) }
      p
    end
  end

  def racine(projet, type) = Recording.find_by!(bucket: projet, recordable_type: type)

  def composer(projet, parent, recordable, titre, il_y_a: 0)
    Current.set(user: @autre, hub: projet.hub) do
      r = Recording.compose!(bucket: projet, creator: @autre, parent: parent, recordable: recordable, title: titre)
      r.update_columns(created_at: il_y_a.days.ago, updated_at: il_y_a.days.ago)
      r
    end
  end

  def lire(projet)
    get "/api/v1/my/projects/#{projet.id}/home"
    assert_response :success
    JSON.parse(response.body)["project_home"]
  end

  def outil(corps, kind) = corps["outils"].find { _1["kind"] == kind }

  test "un membre lit l'en-tête, les outils dans l'ordre des onglets et leurs aperçus" do
    p = projet("Verger des Sources", access: "all_access")
    Current.set(user: @autre, hub: @hub) { p.update!(description: "Plantation participative au printemps.") }
    tableau = racine(p, "MessageBoard")
    %w[Premier Deuxième Troisième Quatrième].each_with_index { |t, i| composer(p, tableau, Message.new, t, il_y_a: 10 - i) }
    todoset = racine(p, "Todoset")
    liste = composer(p, todoset, Todolist.new, "Plantation")
    composer(p, liste, Todo.new, "Creuser").recordable.update!(completed: true)
    composer(p, liste, Todo.new, "Pailler")
    finie = composer(p, todoset, Todolist.new, "Achats")
    composer(p, finie, Todo.new, "Pelles").recordable.update!(completed: true)
    coffre = racine(p, "Vault")
    composer(p, coffre, Document.new, "Plan de plantation")

    corps = lire(p)
    projet = corps["projet"]
    assert_equal "Verger des Sources", projet["name"]
    assert_equal "Plantation participative au printemps.", projet["description"]
    assert_equal "all_access", projet["access"]
    assert_not projet["read_only"]
    assert_not projet["archived"]

    attendu = p.tab_tools(@hub).map(&:kind)
    assert_equal attendu, corps["outils"].map { _1["kind"] } & attendu, "l'ordre des onglets v1"
    messages = outil(corps, "message_board")
    assert_equal tableau.id, messages["racine"]
    assert_equal %w[Quatrième Troisième Deuxième], messages["apercu"].map { _1["title"] }
    taches = outil(corps, "todoset")
    assert_equal [ { "id" => liste.id, "title" => "Plantation", "faites" => 1, "total" => 2 } ], taches["apercu"]
    assert_equal [ "Plan de plantation" ], outil(corps, "vault")["apercu"].map { _1["title"] }
    assert_includes corps["membres"].map { _1["id"] }, @moi.id
  end

  test "l'ouverture par un membre compte comme une visite ; pas pour un lecteur" do
    p = projet("Verger")
    assert_difference -> { ProjectVisit.where(user: @moi, project: p).count }, 1 do
      lire(p)
    end
    ferme = projet("Fermé", membres: [])
    assert_no_difference -> { ProjectVisit.where(user: @moi).count } do
      lire(ferme)
    end
  end

  test "un outil éteint ne remonte pas ; un lien externe porte son adresse et son nom" do
    p = projet("Verger")
    Current.set(user: @autre, hub: @hub) do
      p.tools.find_by!(kind: "vault").update!(enabled: false)
      p.install_tool!(kind: "external_link", creator: @autre, name: "Carte du terrain", url: "https://exemple.org/carte")
    end
    corps = lire(p)
    assert_nil outil(corps, "vault")
    lien = outil(corps, "external_link")
    assert_equal "https://exemple.org/carte", lien["url"]
    assert_equal "Carte du terrain", lien["name"]
    assert_nil lien["racine"]
  end

  test "Mis en avant et les personnes du projet" do
    p = projet("Verger")
    message = composer(p, racine(p, "MessageBoard"), Message.new, "Règles du chantier")
    Current.set(user: @autre, hub: @hub) { message.spotlight!(by: @autre) }
    corps = lire(p)
    assert_equal [ message.id ], corps["mis_en_avant"].map { _1["id"] }
    assert_equal "Règles du chantier", corps["mis_en_avant"].first["title"]
    assert_equal [ @moi.id, @autre.id ].sort, corps["membres"].map { _1["id"] }.sort
  end

  test "le projet se résout dans son hub, sans X-Hub-Id, s'il est l'un des miens" do
    ailleurs = hubs(:catalunya)
    assert @moi.memberships.exists?(hub: ailleurs)
    p = projet("Huerta", hub: ailleurs)
    assert_equal ailleurs.id, lire(p).dig("projet", "hub_id")
  end

  test "projet sur invitation dont je ne suis pas : lecture seule, comme l'écran v1" do
    p = projet("Standard fermé", membres: [])
    corps = lire(p)
    assert corps.dig("projet", "read_only")
    assert_equal "invite_only", corps.dig("projet", "access")
  end

  test "projet archivé : lisible, pastille archivé, toujours écrivable comme en v1" do
    p = projet("Ancien chantier")
    p.update_columns(status: "archived")
    corps = lire(p)
    assert corps.dig("projet", "archived")
    assert_not corps.dig("projet", "read_only")
  end

  test "session Academy fermée, gabarit, corbeille : 404" do
    academy = projet("Session fermée", membres: [], kind: "academy")
    gabarit = projet("Gabarit")
    gabarit.update_columns(is_template: true)
    jete = projet("Jeté")
    jete.update_columns(status: "trashed")
    [ academy, gabarit, jete ].each do |p|
      get "/api/v1/my/projects/#{p.id}/home"
      assert_response :not_found, p.name
      assert_not_includes response.body, p.name
    end
  end

  test "projet d'un hub dont je ne suis pas membre : 404, même avec son X-Hub-Id" do
    ailleurs = hubs(:catalunya)
    ailleurs.memberships.find_or_create_by!(user: @autre) { _1.role = "admin" }
    p = projet("Secret", hub: ailleurs, membres: [])
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{p.id}/home"
    assert_response :not_found
    get "/api/v1/my/projects/#{p.id}/home", headers: { "X-Hub-Id" => ailleurs.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Secret"
  end

  test "seuls les outils-onglets : ni calendrier ni chat" do
    p = projet("Verger", outils: %w[message_board schedule campfire])
    Current.set(user: @autre, hub: @hub) { p.tools.where(kind: %w[schedule campfire]).update_all(enabled: true) }
    kinds = lire(p)["outils"].map { _1["kind"] }
    assert_includes kinds, "message_board"
    assert_empty kinds & %w[schedule campfire]
  end

  test "un lien externe qui n'est pas http(s) ne porte pas d'adresse" do
    p = projet("Verger")
    Current.set(user: @autre, hub: @hub) do
      p.install_tool!(kind: "external_link", creator: @autre, name: "Piège", url: "https://exemple.org/x")
      p.tools.find_by!(kind: "external_link").update_column(:url, "javascript:alert(1)")
    end
    lien = outil(lire(p), "external_link")
    assert(lien.nil? || lien["url"].nil?, "aucune adresse javascript: ne sort")
  end

  test "un élément à la corbeille ou archivé n'est pas dans les aperçus" do
    p = projet("Verger", outils: %w[message_board card_table])
    tableau = racine(p, "MessageBoard")
    composer(p, tableau, Message.new, "Visible")
    composer(p, tableau, Message.new, "Jeté").update_columns(status: "trashed")
    composer(p, tableau, Message.new, "Rangé").update_columns(status: "archived")
    # La première colonne que l'aperçu montre (même ordre que lui : position,
    # puis création). Un `find_by!` sans ordre rendait la ligne que PostgreSQL
    # lit en premier dans le tas : après un UPDATE, ce pouvait être « Terminé »
    # (position 3), hors des trois colonnes de l'aperçu (#87, NoMethodError sur nil).
    colonne = racine(p, "CardTable").children.where(recordable_type: "CardColumn").active.order(:position, :created_at).first!
    composer(p, colonne, Card.new, "Carte vivante")
    composer(p, colonne, Card.new, "Carte jetée").update_columns(status: "trashed")
    composer(p, colonne, Card.new, "Carte rangée").update_columns(status: "archived")
    corps = lire(p)
    assert_equal [ "Visible" ], outil(corps, "message_board")["apercu"].map { _1["title"] }
    ligne = outil(corps, "card_table")["apercu"].find { _1["id"] == colonne.id }
    assert_equal 1, ligne["total"]
  end

  test "lecture seule : la demande d'accès pré-rédigée vers un membre ; rien pour un membre" do
    ferme = projet("Fermé", membres: [])
    demande = lire(ferme).dig("projet", "demande_acces")
    assert_match(/\Amailto:#{Regexp.escape(@autre.email_address)}\?subject=/, demande)
    assert_nil lire(projet("Ouvert")).dig("projet", "demande_acces")
  end

  test "le projet du Builder : 404, sans visite" do
    p = projet("Builder")
    p.update_columns(kind: "builder")
    assert_no_difference -> { ProjectVisit.count } do
      get "/api/v1/my/projects/#{p.id}/home"
    end
    assert_response :not_found
  end

  test "un jeton sans projecto sur un id inexistant : 403, pas 404" do
    reset!
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/0/home", headers: { "Authorization" => "Bearer #{jeton}" }
    assert_response :forbidden
  end

  test "un jeton Bearer sans le scope projecto : 403" do
    p = projet("Verger")
    reset!
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/#{p.id}/home", headers: { "Authorization" => "Bearer #{jeton}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "la barre du projet : étoile, appartenance, quitter, modèle" do
    p = projet("Verger", membres: [ @moi ])
    p.project_memberships.find_by!(user: @moi).update_column(:role, "member") # le rôle par défaut dépend de qui ajoute
    corps = lire(p)["projet"]
    assert_equal @moi.id, corps["moi"]
    assert corps["membre"]
    assert_not corps["etoile"]
    assert corps["peut_quitter"], "un membre qui n'est pas le dernier humain peut quitter"
    assert_not corps["peut_modele"], "un membre simple n'enregistre pas de modèle (réglage du projet)"
    assert_not corps["hq"]

    ProjectMembership.etoiler!(project: p, user: @moi, starred: true)
    assert lire(p)["projet"]["etoile"]
  end

  test "la barre du projet : l'admin du projet enregistre un modèle, pas sur le QG (un modèle n'a pas de page)" do
    p = projet("Verger", membres: [ @moi ])
    p.project_memberships.find_by!(user: @moi).update_column(:role, "admin")
    assert lire(p)["projet"]["peut_modele"]

    memberships(:one_wallonie).update_column(:role, "admin")
    hq = @hub.ensure_hq!(@autre)
    corps = lire(hq)["projet"]
    assert corps["hq"]
    assert_not corps["peut_modele"], "le QG ne s'enregistre pas en modèle"
  end

  test "la barre du projet : le dernier humain du projet ne le quitte pas, un lecteur non plus" do
    seul = Current.set(user: @moi, hub: @hub) do
      pr = Project.create!(hub: @hub, name: "Seul", kind: "circle", creator: @moi, access: "all_access")
      pr.project_memberships.find_or_create_by!(user: @moi)
      pr
    end
    assert_not lire(seul)["projet"]["peut_quitter"]

    lecteur = projet("Fermé aux autres", membres: [])
    lecteur.update!(access: "all_access")
    corps = lire(lecteur)["projet"]
    assert_not corps["membre"]
    assert_not corps["peut_quitter"]
    assert_not corps["etoile"]
  end

  test "le ··· de la v1 : partage Nova, et pour un projet design les liens vers les outils déplacés" do
    p = projet("Verger", membres: [ @moi ])
    corps = lire(p)["projet"]
    assert_equal false, corps["nova_partage"]
    assert_equal false, corps["design"]
    assert_nil corps["conception_url"]
    assert_equal [], corps["outils_anciens"]
    NovaSharingRule.create!(project: p, shared_by: @autre)
    assert_equal true, lire(p)["projet"]["nova_partage"]

    d = projet("Jardin", membres: [ @moi ], outils: [])
    d.update_column(:kind, "design")
    Current.set(user: @autre, hub: @hub) do
      d.install_tool!(kind: "todoset", creator: @autre)
      d.install_tool!(kind: "vault", creator: @autre)
    end
    design = lire(d)["projet"]
    assert_equal true, design["design"]
    assert_equal "/projects/#{d.id}/conception", design["conception_url"]
    urls = design["outils_anciens"].map { _1["url"] }
    assert_includes urls, "/todosets/#{racine(d, "Todoset").id}"
    assert_includes urls, "/vaults/#{racine(d, "Vault").id}"
    assert design["outils_anciens"].all? { _1["nom"].end_with?("(ancien)") }
  end

  test "le bouton Chat : salons allumés avec leur non-lu, éteint, ou hub qui n'offre pas le Chat" do
    p = projet("Verger", membres: [ @moi ], outils: %w[message_board])
    p.project_memberships.find_by!(user: @moi).update_column(:role, "member")
    assert_equal({ "offert" => true, "actif" => false, "peut_gerer" => false, "salons" => [] }, lire(p)["chat"])

    salon = Current.set(user: @autre, hub: @hub) do
      t = p.install_tool!(kind: "campfire", name: "Général", creator: @autre)
      t.update!(settings: { "auto_subscribe" => false })
      t.root_recording
    end
    salon.recordable.lines.create!(creator: @autre, body: "Coucou")
    chat = lire(p)["chat"]
    assert chat["actif"]
    assert_equal [ { "id" => salon.id, "nom" => "Général", "non_lus" => 1 } ], chat["salons"]

    @hub.update!(disabled_tools: [ "campfire" ])
    assert_equal({ "offert" => false, "actif" => false, "peut_gerer" => false, "salons" => [] }, lire(p)["chat"])
  end

  test "la carte Messages : auteur, extrait en texte, commentaires et « lu »" do
    p = projet("Verger")
    tableau = racine(p, "MessageBoard")
    lu = composer(p, tableau, Message.new(body: "<p>Rendez-vous <strong>9h</strong> au parking.</p>"), "Programme", il_y_a: 2)
    neuf = composer(p, tableau, Message.new(body: "<p>Livraison jeudi.</p>"), "Commande", il_y_a: 1)
    Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: p, creator: @moi, parent: lu, recordable: Comment.new(body: "<p>J'y serai.</p>"))
      Recording.compose!(bucket: p, creator: @moi, parent: lu, recordable: Comment.new(body: "<p>Moi aussi.</p>"))
      Recording.compose!(bucket: p, creator: @moi, parent: lu, recordable: Comment.new(body: "<p>Retiré.</p>")).update_columns(status: "trashed")
      Recording.compose!(bucket: p, creator: @moi, parent: tableau, recordable: Message.new(body: "<p>Le mien.</p>"), title: "Le mien")
    end
    lu.mark_read!(@moi)

    lignes = outil(lire(p), "message_board")["apercu"].index_by { _1["title"] }
    programme = lignes.fetch("Programme")
    assert_equal({ "id" => @autre.id, "name" => @autre.display_name }, programme["author"])
    assert_equal "Rendez-vous 9h au parking.", programme["excerpt"]
    assert_equal 2, programme["comments_count"], "un commentaire à la corbeille ne compte pas"
    assert programme["read"]
    assert_equal 0, lignes.fetch("Commande")["comments_count"]
    assert_not lignes.fetch("Commande")["read"], "pas de Read : nouveau pour moi"
    assert lignes.fetch("Le mien")["read"], "mon propre message n'est jamais nouveau pour moi"
    assert_equal neuf.created_at.iso8601, lignes.fetch("Commande")["created_at"]
  end

  # The React message screen loads the page, then POSTs the read (v1 `MessagesController#show`
  # calls `mark_read!`): the Messages card then drops « nouveau », for me only.
  test "la carte Messages : ouvrir le message depuis l'écran le marque lu, une fois, dans le hub du projet" do
    p = projet("Verger")
    message = composer(p, racine(p, "MessageBoard"), Message.new(body: "<p>Livraison jeudi.</p>"), "Commande")
    assert_not outil(lire(p), "message_board")["apercu"].first["read"]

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
    assert_equal [ @moi.id ], Read.where(recording: message).pluck(:user_id), "idempotent: one row, mine"
    assert outil(lire(p), "message_board")["apercu"].first["read"]
  end

  test "la carte Messages : un message jeté, archivé ou d'un autre projet n'y paraît jamais" do
    p = projet("Verger")
    tableau = racine(p, "MessageBoard")
    composer(p, tableau, Message.new(body: "<p>Public.</p>"), "Visible")
    composer(p, tableau, Message.new(body: "<p>Contenu jeté.</p>"), "Jeté").update_columns(status: "trashed")
    composer(p, tableau, Message.new(body: "<p>Contenu rangé.</p>"), "Rangé").update_columns(status: "archived")
    ailleurs = projet("Fermé", membres: [])
    composer(ailleurs, racine(ailleurs, "MessageBoard"), Message.new(body: "<p>Secret du projet fermé.</p>"), "Secret")

    get "/api/v1/my/projects/#{p.id}/home"
    assert_response :success
    assert_equal [ "Visible" ], outil(JSON.parse(response.body)["project_home"], "message_board")["apercu"].map { _1["title"] }
    %w[Jeté Rangé Secret].each { |t| assert_not_includes response.body, t }
    [ "Contenu jeté", "Contenu rangé", "Secret du projet fermé" ].each { |t| assert_not_includes response.body, t }
  end

  test "« Pour toi » : seulement MES tâches non faites de cet outil, la plus pressée d'abord" do
    p = projet("Verger", membres: [ @moi ])
    todoset = racine(p, "Todoset")
    liste = composer(p, todoset, Todolist.new, "Plantation")
    groupe = composer(p, liste, TodoGroup.new, "Haies")
    a_moi = ->(r) { TodoAssignment.create!(todo: r.recordable, user: @moi, assigner: @autre) && r }
    en_retard = a_moi.(composer(p, groupe, Todo.new(due_on: Date.yesterday), "Confirmer les outils"))
    a_moi.(composer(p, liste, Todo.new, "Pailler"))
    demain = a_moi.(composer(p, liste, Todo.new(due_on: Date.tomorrow), "Arroser"))
    a_moi.(composer(p, liste, Todo.new(due_on: 2.days.from_now.to_date), "Quatrième"))
    a_moi.(composer(p, liste, Todo.new(completed: true), "Déjà fait"))
    a_moi.(composer(p, liste, Todo.new, "Jetée")).update_columns(status: "trashed")
    autre = composer(p, liste, Todo.new(due_on: Date.yesterday), "Pour quelqu'un d'autre")
    TodoAssignment.create!(todo: autre.recordable, user: @autre, assigner: @autre)
    composer(p, liste, Todo.new(due_on: Date.yesterday), "Sans personne")
    ailleurs = projet("Autre chantier", membres: [ @moi ])
    a_moi.(composer(ailleurs, composer(ailleurs, racine(ailleurs, "Todoset"), Todolist.new, "Ailleurs"), Todo.new, "Tâche d'ailleurs"))

    pour_moi = outil(lire(p), "todoset")["for_me"]
    assert_equal [ "Confirmer les outils", "Arroser", "Quatrième" ], pour_moi.map { _1["title"] }, "trois au plus, par échéance, les non datées en dernier"
    assert_equal Date.yesterday.iso8601, pour_moi.first["due_on"]
    assert_equal en_retard.id, pour_moi.first["id"]

    # Les datées faites, ma tâche sans date remonte.
    [ en_retard, demain ].each { _1.recordable.update!(completed: true) }
    titres = outil(lire(p), "todoset")["for_me"].map { _1["title"] }
    assert_equal [ "Quatrième", "Pailler" ], titres
    assert_nil outil(lire(p), "todoset")["for_me"].last["due_on"]
    assert_not_includes titres, "Tâche d'ailleurs"
    assert_nil outil(lire(p), "message_board")["for_me"], "« Pour toi » n'existe que sur un outil Tâches"

    # A to-do of mine in a trashed list, or in a group of it, is no longer there.
    jetee = composer(p, todoset, Todolist.new, "Liste jetée")
    a_moi.(composer(p, jetee, Todo.new(due_on: 3.days.ago.to_date), "Dans la liste jetée"))
    a_moi.(composer(p, composer(p, jetee, TodoGroup.new, "Groupe"), Todo.new(due_on: 3.days.ago.to_date), "Dans son groupe"))
    jetee.update_columns(status: "trashed")
    titres = outil(lire(p), "todoset")["for_me"].map { _1["title"] }
    assert_not_includes titres, "Dans la liste jetée"
    assert_not_includes titres, "Dans son groupe"
  end

  test "la carte Documents : modifié par, nature du fichier, nombre d'éléments d'un dossier" do
    p = projet("Verger")
    coffre = racine(p, "Vault")
    doc = composer(p, coffre, Document.new, "Plan de plantation", il_y_a: 1)
    Current.set(user: @moi, hub: @hub) { doc.record_event!(actor: @moi, action: "updated") }
    dossier = composer(p, coffre, Vault.new, "Communication", il_y_a: 2)
    composer(p, dossier, Document.new, "Affiche")
    composer(p, dossier, Document.new, "Flyer")
    composer(p, dossier, Document.new, "Jeté").update_columns(status: "trashed")
    dossier.update_columns(updated_at: 2.days.ago)
    pdf = Current.set(user: @autre, hub: @hub) do
      u = Upload.new
      u.file.attach(io: StringIO.new("%PDF-1.4"), filename: "plants.pdf", content_type: "application/pdf")
      r = Recording.compose!(bucket: p, creator: @autre, parent: coffre, recordable: u, title: "Liste des plants")
      r.update_columns(updated_at: 3.days.ago)
      r
    end

    lignes = outil(lire(p), "vault")["apercu"].index_by { _1["id"] }
    assert_equal @moi.display_name, lignes.fetch(doc.id)["edited_by"], "le dernier à l'avoir modifié"
    assert_equal doc.reload.updated_at.iso8601, lignes.fetch(doc.id)["updated_at"]
    assert_equal 2, lignes.fetch(dossier.id)["items_count"]
    assert_equal @autre.display_name, lignes.fetch(dossier.id)["edited_by"], "sans événement : son auteur"
    assert_equal "pdf", lignes.fetch(pdf.id)["file_kind"]
    assert_nil lignes.fetch(doc.id)["file_kind"]
    assert_nil lignes.fetch(doc.id)["items_count"]

    # An event filed under another project never names who edited this one.
    ailleurs = projet("Autre chantier", membres: [ @moi ])
    Event.create!(bucket: ailleurs, target: pdf, actor: @moi, action: "updated")
    assert_equal @autre.display_name, outil(lire(p), "vault")["apercu"].find { _1["id"] == pdf.id }["edited_by"]
  end

  test "les aperçus enrichis ne coûtent pas une requête par ligne" do
    p = projet("Verger")
    tableau = racine(p, "MessageBoard")
    coffre = racine(p, "Vault")
    todoset = racine(p, "Todoset")
    liste = composer(p, todoset, Todolist.new, "Liste")
    ajouter = lambda do |t|
      message = composer(p, tableau, Message.new(body: "<p>#{t}.</p>"), t)
      Current.set(user: @moi, hub: @hub) { Recording.compose!(bucket: p, creator: @moi, parent: message, recordable: Comment.new(body: "<p>Oui.</p>")) }
      dossier = composer(p, coffre, Vault.new, "Dossier #{t}")
      composer(p, dossier, Document.new, "Dans #{t}")
      fichier = Current.set(user: @autre, hub: @hub) do
        u = Upload.new
        u.file.attach(io: StringIO.new("%PDF-1.4"), filename: "#{t}.pdf", content_type: "application/pdf")
        Recording.compose!(bucket: p, creator: @autre, parent: coffre, recordable: u, title: "Fichier #{t}")
      end
      [ dossier, fichier ].each { |r| Current.set(user: @moi, hub: @hub) { r.record_event!(actor: @moi, action: "updated") } }
      TodoAssignment.create!(todo: composer(p, liste, Todo.new, "Tâche #{t}").recordable, user: @moi, assigner: @autre)
    end
    ajouter.("Un")
    lire(p)
    une = compter_requetes { lire(p) }
    %w[Deux Trois].each { ajouter.(_1) }
    trois = compter_requetes { lire(p) }
    assert_operator trois, :<=, une + 2, "#{une} requêtes pour une ligne, #{trois} pour trois"
  end

  def compter_requetes(&)
    n = 0
    compteur = ->(*, payload) { n += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(compteur, "sql.active_record", &)
    n
  end

  test "sans session : 401" do
    p = projet("Verger")
    reset!
    get "/api/v1/my/projects/#{p.id}/home"
    assert_response :unauthorized
  end
end
