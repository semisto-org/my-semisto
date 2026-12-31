require "test_helper"

# v2, la recherche de la couche perso (GET /api/v1/my/search). Ce que ce banc gèle :
# - tous mes hubs, chaque ligne avec son hub, son type, son projet, sa date ;
# - la règle d'accès de la v1, hub par hub (`visible_to`) : jamais le projet sur
#   invitation d'un autre, jamais une session Academy fermée, jamais un autre
#   hub, jamais la corbeille ni `builder_notes` ;
# - les facettes de la v1 (outil dont « chats », tri, période, personne, masquer les chats,
#   archivés, projets, projet courant, un seul hub) et l'extrait surligné ;
# - les sections de la page v1 : projets (nom), conversations (chat et messages directs),
#   contacts, et les listes des filtres, chacune avec la règle d'accès de la v1 ;
# - 401 sans session.
class ApiMySearchTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout le hub
    @orchard = projet("Verger", membre: true)
    sign_in_as @me
  end

  def projet(name, membre: false, hub: @hub, **attrs)
    p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, **attrs)
    p.project_memberships.create!(user: @me) if membre
    p.project_memberships.create!(user: @other_one)
    p
  end

  # Le tableau d'annonces du projet, installé une fois. L'auteur est @autre,
  # membre partout : la garde d'écriture du modèle le laisse poster.
  def annonces(project)
    @tables ||= {}
    @tables[project.id] ||= Current.set(user: @other_one, hub: project.hub) do
      project.install_tool!(kind: "message_board", name: "Annonces", creator: @other_one).root_recording
    end
  end

  # `message` est déjà un nom de Minitest : on poste.
  def poster(project, title, corps: nil)
    table = annonces(project)
    Current.set(user: @other_one, hub: project.hub) do
      m = Message.new
      m.body = corps if corps
      Recording.compose!(bucket: project, creator: @other_one, parent: table, recordable: m, title: title)
    end
  end

  def chercher(params = {})
    get "/api/v1/my/search", params: params
    assert_response :success
    JSON.parse(response.body)["my_search"]
  end

  def titres(body) = body["resultats"].map { _1["title"] }

  test "une requête vide ne rend rien, avec mes hubs et les outils" do
    body = chercher
    assert_equal [], body["resultats"]
    assert_includes body["hubs"].map { _1["id"] }, @hub.id
    assert_includes body["outils"].map { _1["key"] }, "todos"
  end

  test "un résultat porte son hub, son type, son projet, sa date et l'extrait surligné" do
    poster(@orchard, "Taille des pommiers", corps: "<p>On prévoit la taille des pommiers en février.</p>")
    body = chercher(q: "pommiers")
    row = body["resultats"].find { _1["title"] == "Taille des pommiers" }
    assert row
    assert_equal @hub.id, row["hub_id"]
    assert_equal "Message", row["type"]
    assert_equal "Message", row["type_label"]
    assert_equal({ "id" => @orchard.id, "name" => "Verger" }, row["projet"])
    assert row["date"].present?
    assert_equal @other_one.display_name, row["auteur"]
    found = row["extrait"].select { _1["trouve"] }.map { _1["texte"] }
    assert_equal [ "pommiers" ], found
  end

  test "insensible aux accents, comme la v1" do
    poster(@orchard, "Récolte des noisettes")
    assert_includes titres(chercher(q: "recolte")), "Récolte des noisettes"
  end

  test "jamais le projet sur invitation d'un autre, même s'il est lisible en v1" do
    private = projet("Pépinière privée", access: "invite_only")
    poster(private, "Pommiers greffés en secret")
    open = projet("Ouvert à tous", access: "all_access")
    poster(open, "Pommiers pour tous")
    body = chercher(q: "pommiers")
    assert_not_includes titres(body), "Pommiers greffés en secret"
    assert_includes titres(body), "Pommiers pour tous"
  end

  test "jamais une session Academy fermée" do
    session = projet("Session fermée", kind: "academy", access: "invite_only")
    poster(session, "Pommiers de la session")
    assert_not_includes titres(chercher(q: "pommiers")), "Pommiers de la session"
  end

  test "jamais la corbeille, ni l'archivé" do
    poster(@orchard, "Pommiers jetés").trash!
    poster(@orchard, "Pommiers rangés").update!(status: "archived")
    poster(@orchard, "Pommiers vivants")
    body = chercher(q: "pommiers")
    assert_equal [ "Pommiers vivants" ], titres(body)
  end

  test "mes autres hubs y sont, chaque ligne avec son hub" do
    catalunya = hubs(:catalunya)
    poster(projet("Bosc", membre: true, hub: catalunya), "Pommiers catalans")
    body = chercher(q: "pommiers")
    catalan = body["resultats"].find { _1["title"] == "Pommiers catalans" }
    assert catalan
    assert_equal catalunya.id, catalan["hub_id"]
    assert_equal [ @hub.id, catalunya.id ].sort, body["hubs"].map { _1["id"] }.sort
  end

  test "jamais un hub dont je ne suis pas membre, même membre du projet" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    poster(projet("Étranger", membre: true, hub: elsewhere, access: "all_access"), "Pommiers étrangers")
    poster(@orchard, "Pommiers d'ici")

    body = chercher(q: "pommiers")
    assert_equal [ "Pommiers d'ici" ], titres(body)
    assert_not_includes body["hubs"].map { _1["id"] }, elsewhere.id
  end

  test "facettes : outil, tri par pertinence ou récence, période" do
    old = poster(@orchard, "Pommiers d'antan")
    old.update_columns(updated_at: 2.years.ago)
    single_body = poster(@orchard, "Note", corps: "<p>parler des pommiers</p>")
    title = poster(@orchard, "Pommiers récents")
    single_body.update_columns(updated_at: 1.minute.from_now)

    assert_equal [ "Pommiers récents", "Note" ], titres(chercher(q: "pommiers")), "le titre d'abord, puis le seul corps"
    assert_equal [ "Note", "Pommiers récents" ], titres(chercher(q: "pommiers", tri: "most_recent"))
    assert_includes titres(chercher(q: "pommiers", periode: "all_time")), "Pommiers d'antan"
    assert_equal [], titres(chercher(q: "pommiers", outil: "todos"))
    assert_equal "best_match", chercher(q: "x", tri: "n-importe")["tri"]
    assert title
  end

  test "pertinence avant la limite : un vieux titre passe devant cent corps récents, et le plafond se dit" do
    old = poster(@orchard, "Pommiers d'automne")
    old.update_columns(updated_at: 3.months.ago)
    101.times { |i| poster(@orchard, "Note #{i}", corps: "<p>parler des pommiers</p>") }

    body = chercher(q: "pommiers")
    assert_equal "Pommiers d'automne", body["resultats"].first["title"]
    assert_equal 100, body["resultats"].size
    assert body["tronque"], "plus de cent résultats : l'écran invite à préciser"
    assert_not chercher(q: "automne")["tronque"]
  end

  test "les extras par type : l'heure d'un événement, l'état et les assignés d'une tâche" do
    Current.set(user: @other_one, hub: @hub) do
      list = @orchard.install_tool!(kind: "todoset", name: "Tâches", creator: @other_one).root_recording
      the_task = Recording.compose!(bucket: @orchard, creator: @other_one, parent: list, recordable: Todo.new, title: "Tailler les pommiers")
      the_task.recordable.assignees << @me
      agenda = @orchard.install_tool!(kind: "schedule", name: "Agenda", creator: @other_one).root_recording
      start = Time.zone.parse("2026-12-03 14:30")
      Recording.compose!(bucket: @orchard, creator: @other_one, parent: agenda, title: "Visite des pommiers",
                         recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 1.hour))
    end

    body = chercher(q: "pommiers")
    task = body["resultats"].find { _1["title"] == "Tailler les pommiers" }
    assert_equal({ "faite" => false, "assignes" => [ @me.display_name ] }, task["tache"])
    assert_nil task["evenement"]
    event = body["resultats"].find { _1["title"] == "Visite des pommiers" }
    assert_equal false, event["evenement"]["toute_la_journee"]
    assert_equal Time.zone.parse("2026-12-03 14:30").iso8601, event["evenement"]["debut"]
  end

  test "un admin du hub A ne voit pas le contenu sur invitation du hub B" do
    memberships(:one_wallonie).update!(role: "admin")
    memberships(:one_catalunya).update_column(:role, "member")
    poster(projet("Fermé en Wallonie", access: "invite_only"), "Pommiers wallons")
    poster(projet("Fermé en Catalunya", hub: hubs(:catalunya), access: "invite_only"), "Pommiers catalans")
    body = chercher(q: "pommiers")
    assert_includes titres(body), "Pommiers wallons", "admin en Wallonie : tout le hub"
    assert_not_includes titres(body), "Pommiers catalans", "simple membre en Catalunya : pas l'invitation des autres"
  end

  test "la requête est tronquée à 200 caractères" do
    assert_equal 200, chercher(q: "p" * 500)["q"].size
  end

  # ── Les filtres de la page v1 ────────────────────────────────────────────────

  # Le salon du projet, installé une fois.
  def salon(project, nom: "Chat")
    @channels ||= {}
    @channels[project.id] ||= Current.set(user: @other_one, hub: project.hub) { project.install_tool!(kind: "campfire", name: nom, creator: @other_one).root_recording }
  end

  def chat_row(project, text, auteur: @other_one)
    chat = salon(project)
    Current.set(user: auteur, hub: project.hub) { chat.recordable.lines.create!(creator: auteur, body: text) }
  end

  def conversations(body) = body["conversations"].map { _1["extrait"].map { |m| m["texte"] }.join }

  test "personne : seuls les contenus et les lignes de cet auteur ; un auteur hors de mes hubs est ignoré et dit" do
    poster(@orchard, "Pommiers de l'autre")
    Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: @orchard, creator: @me, parent: annonces(@orchard), recordable: Message.new, title: "Pommiers de moi")
    end
    chat_row(@orchard, "Les pommiers chez moi", auteur: @me)
    chat_row(@orchard, "Les pommiers chez l'autre")

    body = chercher(q: "pommiers", personne: @other_one.id)
    assert_equal [ "Pommiers de l'autre" ], titres(body)
    assert_equal [ "Les pommiers chez l'autre" ], conversations(body)
    assert_equal @other_one.id, body["personne"]
    assert_equal false, body["personne_ignoree"]

    foreign = User.create!(email_address: "ailleurs-recherche@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    ignored = chercher(q: "pommiers", personne: foreign.id)
    assert_nil ignored["personne"]
    assert ignored["personne_ignoree"]
    assert_equal 2, titres(ignored).size, "le filtre ignoré ne restreint rien"
    assert_not_includes ignored["facettes"]["personnes"].map { _1["id"] }, foreign.id
  end

  test "sans_chats : ni le salon, ni les lignes de chat, ni les messages directs" do
    chat = salon(@orchard)
    chat.update!(title: "Salon des pommiers")
    chat.recordable.lines.create!(creator: @other_one, body: "Les pommiers au chat")
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ]).ping_messages.create!(creator: @other_one, body: "Pommiers en direct")

    body = chercher(q: "pommiers")
    assert_includes titres(body), "Salon des pommiers"
    assert_equal 2, body["conversations"].size

    body = chercher(q: "pommiers", sans_chats: "1")
    assert_not_includes titres(body), "Salon des pommiers"
    assert_equal [], body["conversations"]
    assert body["sans_chats"]
  end

  test "archives : l'archivé revient quand on le demande, jamais la corbeille" do
    poster(@orchard, "Pommiers rangés").update!(status: "archived")
    poster(@orchard, "Pommiers jetés").trash!
    poster(@orchard, "Pommiers vivants")

    assert_equal [ "Pommiers vivants" ], titres(chercher(q: "pommiers"))
    body = chercher(q: "pommiers", archives: "1")
    assert_equal [ "Pommiers rangés", "Pommiers vivants" ], titres(body).sort
    assert body["archives"]
  end

  test "outil chats : le salon et les conversations ; un autre outil écarte les conversations" do
    chat = salon(@orchard)
    chat.update!(title: "Salon des pommiers")
    chat.recordable.lines.create!(creator: @other_one, body: "Les pommiers au chat")
    poster(@orchard, "Pommiers au tableau")

    body = chercher(q: "pommiers", outil: "chats")
    assert_equal [ "Salon des pommiers" ], titres(body)
    assert_equal 1, body["conversations"].size
    assert_equal [], chercher(q: "pommiers", outil: "messages")["conversations"]
  end

  test "projets : restreint aux projets choisis (liste, virgules ou projet courant), jamais un projet fermé ou d'un autre hub" do
    bosc = projet("Bosc", membre: true)
    poster(@orchard, "Pommiers du verger")
    poster(bosc, "Pommiers du bosc")
    chat_row(@orchard, "Les pommiers du verger au chat")
    chat_row(bosc, "Les pommiers du bosc au chat")
    closed = projet("Fermé", access: "invite_only")
    poster(closed, "Pommiers fermés")
    elsewhere = projet("Ailleurs", membre: true, hub: hubs(:catalunya))
    poster(elsewhere, "Pommiers d'ailleurs")

    assert_equal [ "Pommiers du verger" ], titres(chercher(q: "pommiers", projets: [ @orchard.id.to_s ]))
    body = chercher(q: "pommiers", projets: "#{@orchard.id},#{bosc.id}")
    assert_equal [ "Pommiers du bosc", "Pommiers du verger" ], titres(body).sort
    assert_equal [ "Bosc", "Verger" ], body["projets"].map { _1["name"] }.sort

    current = chercher(q: "pommiers", portee: "current", projet: bosc.id, projets: @orchard.id.to_s)
    assert_equal [ "Pommiers du bosc" ], titres(current), "le projet courant remplace les puces, comme en v1"
    assert_equal [ "Les pommiers du bosc au chat" ], conversations(current)

    # Un projet fermé (que je ne lis pas) ou d'un hub qui n'est pas dans ma recherche ne restreint rien et ne se nomme pas.
    body = chercher(q: "pommiers", projets: "#{closed.id}", hub_id: @hub.id)
    assert_equal [], body["projets"]
    assert_not_includes titres(body), "Pommiers fermés"
    assert_not_includes titres(chercher(q: "pommiers", projets: elsewhere.id.to_s, hub_id: @hub.id)), "Pommiers d'ailleurs"
  end

  test "restreindre à un projet écarte les messages directs, qui n'appartiennent à aucun" do
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ]).ping_messages.create!(creator: @other_one, body: "Ping sur les pommiers")
    chat_row(@orchard, "Chat sur les pommiers")

    assert_equal 2, chercher(q: "pommiers")["conversations"].size
    assert_equal [ "Chat sur les pommiers" ], conversations(chercher(q: "pommiers", projets: @orchard.id.to_s))
  end

  test "un projet archivé reste une puce valable (on arrive de sa page), un gabarit ne remonte pas dans les projets trouvés" do
    archive = projet("Pommiers d'hier", membre: true)
    poster(archive, "Pommiers anciens")
    archive.update!(status: "archived")
    template = projet("Pommiers modèle", membre: true, is_template: true)
    active = projet("Pommiers actifs", membre: true)

    body = chercher(q: "pommiers", projets: archive.id.to_s, archives: "1")
    assert_equal [ archive.id ], body["projets"].map { _1["id"] }
    assert_equal [ "Pommiers anciens" ], titres(body)
    assert_equal [ active.id ], body["projets_trouves"].map { _1["id"] }
    assert_not_includes body["facettes"]["projets"].map { _1["id"] }, template.id
  end

  test "projets trouvés : par le nom, avec la visibilité de la v1 (admin du hub : tout ; membre : ouverts et les siens)" do
    open = projet("Pommiers ouverts", access: "all_access")
    mine = projet("Pommiers à moi", membre: true)
    closed = projet("Pommiers fermés", access: "invite_only")
    body = chercher(q: "pommiers")
    assert_equal [ "Pommiers ouverts", "Pommiers à moi" ], body["projets_trouves"].map { _1["name"] }.sort
    assert_equal [ @hub.id ], body["projets_trouves"].map { _1["hub_id"] }.uniq
    assert_not_includes body["facettes"]["projets"].map { _1["name"] }, "Pommiers fermés", "la liste des puces suit la même règle"

    memberships(:one_wallonie).update_column(:role, "admin")
    assert_includes chercher(q: "pommiers")["projets_trouves"].map { _1["name"] }, "Pommiers fermés"
    assert open && mine && closed
  end

  test "projets et contacts ignorent les autres filtres, comme en v1" do
    projet("Pommiers du coin", membre: true)
    @hub.contacts.create!(kind: "person", first_name: "Pomme", last_name: "Exemple", email: "pomme@exemple.org")
    body = chercher(q: "pomm", outil: "todos", sans_chats: "1", periode: "last_12_months", personne: @other_one.id)
    assert_equal [ "Pommiers du coin" ], body["projets_trouves"].map { _1["name"] }
    assert_equal [ "pomme@exemple.org" ], body["contacts"].map { _1["email"] }
  end

  test "contacts : un jeton Bearer projecto seul n'en lit aucun, la session de l'écran les garde" do
    @hub.contacts.create!(kind: "person", first_name: "Pomme", last_name: "Exemple", email: "pomme@exemple.org")
    assert_equal [ "pomme@exemple.org" ], chercher(q: "pomme")["contacts"].map { _1["email"] }

    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: [ "projecto" ])
    get "/api/v1/my/search", params: { q: "pomme" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal [], JSON.parse(response.body)["my_search"]["contacts"]
  end

  test "contacts : ceux de mes hubs, nom ou e-mail, jamais ceux d'un hub dont je ne suis pas ; au plus 20 par hub" do
    @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    hubs(:catalunya).contacts.create!(kind: "person", first_name: "Joan", last_name: "Exemple", email: "joan@exemple.org")
    unknown = Hub.create!(name: "Hub étranger", slug: "etranger-recherche")
    unknown.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org")
    25.times { |i| @hub.contacts.create!(kind: "person", first_name: "Marc#{i}", last_name: "Exemple", email: "marc#{i}@exemple.org") }

    body = chercher(q: "exemple")
    emails = body["contacts"].map { _1["email"] }
    assert_includes emails, "joan@exemple.org", "un autre de mes hubs"
    assert_not_includes emails, "zoe@exemple.org", "un hub dont je ne suis pas membre"
    assert_equal 20, body["contacts"].count { _1["hub_id"] == @hub.id }
    assert_equal %w[email hub_id id nom], body["contacts"].first.keys.sort
    assert_equal [ "Pépinière Exemple" ], chercher(q: "pépinière")["contacts"].map { _1["nom"] }
    assert_equal [ hubs(:catalunya).id ], chercher(q: "exemple", hub_id: hubs(:catalunya).id)["contacts"].map { _1["hub_id"] }.uniq
  end

  test "conversations : une ligne de chat de mes projets, un message direct de MES conversations, avec un lien vers la Messagerie" do
    chat = salon(@orchard)
    row = chat.recordable.lines.create!(creator: @other_one, body: "On décide le sarrasin en deuxième rotation")
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    message = conversation.ping_messages.create!(creator: @other_one, body: "Tu passes pour le sarrasin jeudi ?")

    body = chercher(q: "sarrasin")
    chat_hit = body["conversations"].find { _1["kind"] == "chat" }
    ping_hit = body["conversations"].find { _1["kind"] == "ping" }
    assert_equal MessagingHub::Links.salon(chat, message: row.id, hub: @hub.id), chat_hit["url"]
    assert_equal MessagingHub::Links.direct(conversation, message: message.id, hub: @hub.id), ping_hit["url"]
    assert_equal "Ligne de chat", chat_hit["label"]
    assert_equal "Message direct", ping_hit["label"]
    assert_equal "Verger", chat_hit["lieu"].split(" · ").last
    assert_equal @other_one.display_name, ping_hit["lieu"]
    assert_equal @other_one.display_name, chat_hit["auteur"]
    assert_equal [ "sarrasin" ], chat_hit["extrait"].select { _1["trouve"] }.map { _1["texte"] }
    assert ping_hit["date"].present?
    assert_equal @hub.id, chat_hit["hub_id"]
  end

  test "conversations : jamais le chat d'un projet fermé, ni un message direct dont je ne suis pas, ni celui d'un autre hub, ni hors période" do
    closed = projet("Fermé", access: "invite_only")
    chat_row(closed, "sarrasin2027 du projet fermé")
    third_party = User.create!(email_address: "tiers-recherche@exemple.org", first_name: "Tim", last_name: "Tiers", password: "secret-secret-1")
    [ @other_one, third_party ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    PingConversation.one_on_one(hub: @hub, users: [ @other_one, third_party ]).ping_messages.create!(creator: @other_one, body: "sarrasin2027 entre nous")
    elsewhere = projet("Bosc", membre: true, hub: hubs(:catalunya))
    chat_row(elsewhere, "sarrasin2027 de Catalunya")
    former = chat_row(@orchard, "sarrasin2027 d'il y a longtemps")
    former.update_columns(created_at: 2.years.ago)

    body = chercher(q: "sarrasin2027")
    assert_equal [ "sarrasin2027 de Catalunya" ], conversations(body), "mon autre hub y est, rien d'autre"
    assert_equal [ hubs(:catalunya).id ], body["conversations"].map { _1["hub_id"] }
    assert_equal [ "sarrasin2027 de Catalunya" ], conversations(chercher(q: "sarrasin2027", hub_id: hubs(:catalunya).id))
    assert_equal [], conversations(chercher(q: "sarrasin2027", hub_id: @hub.id))
    assert_equal [ "sarrasin2027 d'il y a longtemps" ], conversations(chercher(q: "sarrasin2027", hub_id: @hub.id, periode: "all_time"))
  end

  test "conversations : au plus 50, les plus récentes d'abord" do
    chat = salon(@orchard)
    55.times { |i| chat.recordable.lines.create!(creator: @other_one, body: "sarrasin numéro #{i}").update_columns(created_at: (i + 1).minutes.ago) }
    body = chercher(q: "sarrasin")
    assert_equal 50, body["conversations"].size
    assert_equal "sarrasin numéro 0", conversations(body).first
  end

  test "hub_id : un seul de mes hubs ; un hub dont je ne suis pas membre est ignoré (tous mes hubs)" do
    catalunya = hubs(:catalunya)
    poster(projet("Bosc", membre: true, hub: catalunya), "Pommiers catalans")
    poster(@orchard, "Pommiers wallons")
    assert_equal [ "Pommiers catalans" ], titres(chercher(q: "pommiers", hub_id: catalunya.id))
    assert_equal catalunya.id, chercher(q: "pommiers", hub_id: catalunya.id)["hub_id"]
    assert_equal [ "Pommiers wallons" ], titres(chercher(q: "pommiers", hub_id: @hub.id))

    foreign = Hub.create!(name: "Hub étranger", slug: "etranger-recherche")
    body = chercher(q: "pommiers", hub_id: foreign.id)
    assert_equal 2, titres(body).size
    assert_nil body["hub_id"]
    assert_not_includes body["hubs"].map { _1["id"] }, foreign.id
  end

  test "facettes : les personnes et les projets de mes hubs cherchés seulement, rien sans terme" do
    catalunya = hubs(:catalunya)
    elsewhere = User.create!(email_address: "catalan-recherche@exemple.org", first_name: "Jordi", last_name: "Catalan", password: "secret-secret-1")
    catalunya.memberships.create!(user: elsewhere, role: "member")
    projet("Bosc", membre: true, hub: catalunya)

    assert_equal({ "personnes" => [], "projets" => [] }, chercher["facettes"])
    all = chercher(q: "x")["facettes"]
    assert_includes all["personnes"].map { _1["id"] }, elsewhere.id
    assert_equal %w[id name], all["personnes"].first.keys.sort, "ni e-mail ni rien d'autre"
    wallon = chercher(q: "x", hub_id: @hub.id)["facettes"]
    assert_not_includes wallon["personnes"].map { _1["id"] }, elsewhere.id
    assert_includes wallon["projets"].map { _1["name"] }, "Verger"
    assert_not_includes wallon["projets"].map { _1["name"] }, "Bosc"
  end

  test "des paramètres forgés (tableaux, objets, ids absurdes) ne cassent rien" do
    get "/api/v1/my/search", params: { q: "pommiers", person: [ "x" ], projects: { a: 1 }, hub_id: "1; DROP", portee: "current", projet: "zéro", sans_chats: "peut-être" }
    assert_response :success
    get "/api/v1/my/search", params: { q: "pommiers", projects: [ "1", "x", "-2", "99999999999999999999" ] }
    assert_response :success
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    token = ApiToken.create!(user: @me, hub: @hub, name: "test-financio", scopes: %w[financio])
    get "/api/v1/my/search", params: { q: "pommiers" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/search", params: { q: "pommiers" }
    assert_response :unauthorized
  end
end
