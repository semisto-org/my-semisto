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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout le hub
    @verger = projet("Verger", membre: true)
    sign_in_as @moi
  end

  def projet(nom, membre: false, hub: @hub, **attrs)
    p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, **attrs)
    p.project_memberships.create!(user: @moi) if membre
    p.project_memberships.create!(user: @autre)
    p
  end

  # Le tableau d'annonces du projet, installé une fois. L'auteur est @autre,
  # membre partout : la garde d'écriture du modèle le laisse poster.
  def annonces(projet)
    @tableaux ||= {}
    @tableaux[projet.id] ||= Current.set(user: @autre, hub: projet.hub) do
      projet.install_tool!(kind: "message_board", name: "Annonces", creator: @autre).root_recording
    end
  end

  # `message` est déjà un nom de Minitest : on poste.
  def poster(projet, titre, corps: nil)
    tableau = annonces(projet)
    Current.set(user: @autre, hub: projet.hub) do
      m = Message.new
      m.body = corps if corps
      Recording.compose!(bucket: projet, creator: @autre, parent: tableau, recordable: m, title: titre)
    end
  end

  def chercher(params = {})
    get "/api/v1/my/search", params: params
    assert_response :success
    JSON.parse(response.body)["my_search"]
  end

  def titres(corps) = corps["resultats"].map { _1["title"] }

  test "une requête vide ne rend rien, avec mes hubs et les outils" do
    corps = chercher
    assert_equal [], corps["resultats"]
    assert_includes corps["hubs"].map { _1["id"] }, @hub.id
    assert_includes corps["outils"].map { _1["key"] }, "todos"
  end

  test "un résultat porte son hub, son type, son projet, sa date et l'extrait surligné" do
    poster(@verger, "Taille des pommiers", corps: "<p>On prévoit la taille des pommiers en février.</p>")
    corps = chercher(q: "pommiers")
    ligne = corps["resultats"].find { _1["title"] == "Taille des pommiers" }
    assert ligne
    assert_equal @hub.id, ligne["hub_id"]
    assert_equal "Message", ligne["type"]
    assert_equal "Message", ligne["type_label"]
    assert_equal({ "id" => @verger.id, "name" => "Verger" }, ligne["projet"])
    assert ligne["date"].present?
    assert_equal @autre.display_name, ligne["auteur"]
    trouves = ligne["extrait"].select { _1["trouve"] }.map { _1["texte"] }
    assert_equal [ "pommiers" ], trouves
  end

  test "insensible aux accents, comme la v1" do
    poster(@verger, "Récolte des noisettes")
    assert_includes titres(chercher(q: "recolte")), "Récolte des noisettes"
  end

  test "jamais le projet sur invitation d'un autre, même s'il est lisible en v1" do
    prive = projet("Pépinière privée", access: "invite_only")
    poster(prive, "Pommiers greffés en secret")
    ouvert = projet("Ouvert à tous", access: "all_access")
    poster(ouvert, "Pommiers pour tous")
    corps = chercher(q: "pommiers")
    assert_not_includes titres(corps), "Pommiers greffés en secret"
    assert_includes titres(corps), "Pommiers pour tous"
  end

  test "jamais une session Academy fermée" do
    session = projet("Session fermée", kind: "academy", access: "invite_only")
    poster(session, "Pommiers de la session")
    assert_not_includes titres(chercher(q: "pommiers")), "Pommiers de la session"
  end

  test "jamais la corbeille, ni l'archivé" do
    poster(@verger, "Pommiers jetés").trash!
    poster(@verger, "Pommiers rangés").update!(status: "archived")
    poster(@verger, "Pommiers vivants")
    corps = chercher(q: "pommiers")
    assert_equal [ "Pommiers vivants" ], titres(corps)
  end

  test "jamais builder_notes ; une demande du Builder sort une seule fois, sous un de mes hubs" do
    demande = Recording.compose!(bucket: Project.builder, creator: @autre,
                                 recordable: BuilderRequest.new(kind: "bug"), title: "Agrume au verger")
    demande.recordable.update!(builder_notes: "<div>Mot-clé pamplemousse.</div>")

    assert_not_includes titres(chercher(q: "pamplemousse")), "Agrume au verger"
    corps = chercher(q: "agrume")
    lignes = corps["resultats"].select { _1["id"] == demande.id }
    assert_equal 1, lignes.size, "l'exception Builder ouvre la demande depuis chacun de mes hubs : une ligne, pas deux"
    assert_includes corps["hubs"].map { _1["id"] }, lignes.first["hub_id"]
  end

  test "mes autres hubs y sont, chaque ligne avec son hub" do
    catalunya = hubs(:catalunya)
    poster(projet("Bosc", membre: true, hub: catalunya), "Pommiers catalans")
    corps = chercher(q: "pommiers")
    catalan = corps["resultats"].find { _1["title"] == "Pommiers catalans" }
    assert catalan
    assert_equal catalunya.id, catalan["hub_id"]
    assert_equal [ @hub.id, catalunya.id ].sort, corps["hubs"].map { _1["id"] }.sort
  end

  test "jamais un hub dont je ne suis pas membre, même membre du projet" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    poster(projet("Étranger", membre: true, hub: ailleurs, access: "all_access"), "Pommiers étrangers")
    poster(@verger, "Pommiers d'ici")

    corps = chercher(q: "pommiers")
    assert_equal [ "Pommiers d'ici" ], titres(corps)
    assert_not_includes corps["hubs"].map { _1["id"] }, ailleurs.id
  end

  test "facettes : outil, tri par pertinence ou récence, période" do
    vieux = poster(@verger, "Pommiers d'antan")
    vieux.update_columns(updated_at: 2.years.ago)
    corps_seul = poster(@verger, "Note", corps: "<p>parler des pommiers</p>")
    titre = poster(@verger, "Pommiers récents")
    corps_seul.update_columns(updated_at: 1.minute.from_now)

    assert_equal [ "Pommiers récents", "Note" ], titres(chercher(q: "pommiers")), "le titre d'abord, puis le seul corps"
    assert_equal [ "Note", "Pommiers récents" ], titres(chercher(q: "pommiers", tri: "most_recent"))
    assert_includes titres(chercher(q: "pommiers", periode: "all_time")), "Pommiers d'antan"
    assert_equal [], titres(chercher(q: "pommiers", outil: "todos"))
    assert_equal "best_match", chercher(q: "x", tri: "n-importe")["tri"]
    assert titre
  end

  test "pertinence avant la limite : un vieux titre passe devant cent corps récents, et le plafond se dit" do
    vieux = poster(@verger, "Pommiers d'automne")
    vieux.update_columns(updated_at: 3.months.ago)
    101.times { |i| poster(@verger, "Note #{i}", corps: "<p>parler des pommiers</p>") }

    corps = chercher(q: "pommiers")
    assert_equal "Pommiers d'automne", corps["resultats"].first["title"]
    assert_equal 100, corps["resultats"].size
    assert corps["tronque"], "plus de cent résultats : l'écran invite à préciser"
    assert_not chercher(q: "automne")["tronque"]
  end

  test "les extras par type : l'heure d'un événement, l'état et les assignés d'une tâche" do
    Current.set(user: @autre, hub: @hub) do
      liste = @verger.install_tool!(kind: "todoset", name: "Tâches", creator: @autre).root_recording
      tache = Recording.compose!(bucket: @verger, creator: @autre, parent: liste, recordable: Todo.new, title: "Tailler les pommiers")
      tache.recordable.assignees << @moi
      agenda = @verger.install_tool!(kind: "schedule", name: "Agenda", creator: @autre).root_recording
      debut = Time.zone.parse("2026-12-03 14:30")
      Recording.compose!(bucket: @verger, creator: @autre, parent: agenda, title: "Visite des pommiers",
                         recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 1.hour))
    end

    corps = chercher(q: "pommiers")
    tache = corps["resultats"].find { _1["title"] == "Tailler les pommiers" }
    assert_equal({ "faite" => false, "assignes" => [ @moi.display_name ] }, tache["tache"])
    assert_nil tache["evenement"]
    evenement = corps["resultats"].find { _1["title"] == "Visite des pommiers" }
    assert_equal false, evenement["evenement"]["toute_la_journee"]
    assert_equal Time.zone.parse("2026-12-03 14:30").iso8601, evenement["evenement"]["debut"]
  end

  test "un admin du hub A ne voit pas le contenu sur invitation du hub B" do
    memberships(:one_wallonie).update!(role: "admin")
    memberships(:one_catalunya).update_column(:role, "member")
    poster(projet("Fermé en Wallonie", access: "invite_only"), "Pommiers wallons")
    poster(projet("Fermé en Catalunya", hub: hubs(:catalunya), access: "invite_only"), "Pommiers catalans")
    corps = chercher(q: "pommiers")
    assert_includes titres(corps), "Pommiers wallons", "admin en Wallonie : tout le hub"
    assert_not_includes titres(corps), "Pommiers catalans", "simple membre en Catalunya : pas l'invitation des autres"
  end

  test "une demande du Builder jetée ne sort pas" do
    demande = Recording.compose!(bucket: Project.builder, creator: @autre,
                                 recordable: BuilderRequest.new(kind: "bug"), title: "Agrume jeté")
    demande.trash!
    assert_not_includes titres(chercher(q: "agrume")), "Agrume jeté"
  end

  test "la requête est tronquée à 200 caractères" do
    assert_equal 200, chercher(q: "p" * 500)["q"].size
  end

  # ── Les filtres de la page v1 ────────────────────────────────────────────────

  # Le salon du projet, installé une fois.
  def salon(projet, nom: "Chat")
    @salons ||= {}
    @salons[projet.id] ||= Current.set(user: @autre, hub: projet.hub) { projet.install_tool!(kind: "campfire", name: nom, creator: @autre).root_recording }
  end

  def ligne_de_chat(projet, texte, auteur: @autre)
    chat = salon(projet)
    Current.set(user: auteur, hub: projet.hub) { chat.recordable.lines.create!(creator: auteur, body: texte) }
  end

  def conversations(corps) = corps["conversations"].map { _1["extrait"].map { |m| m["texte"] }.join }

  test "personne : seuls les contenus et les lignes de cet auteur ; un auteur hors de mes hubs est ignoré et dit" do
    poster(@verger, "Pommiers de l'autre")
    Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: @verger, creator: @moi, parent: annonces(@verger), recordable: Message.new, title: "Pommiers de moi")
    end
    ligne_de_chat(@verger, "Les pommiers chez moi", auteur: @moi)
    ligne_de_chat(@verger, "Les pommiers chez l'autre")

    corps = chercher(q: "pommiers", personne: @autre.id)
    assert_equal [ "Pommiers de l'autre" ], titres(corps)
    assert_equal [ "Les pommiers chez l'autre" ], conversations(corps)
    assert_equal @autre.id, corps["personne"]
    assert_equal false, corps["personne_ignoree"]

    etranger = User.create!(email_address: "ailleurs-recherche@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    ignore = chercher(q: "pommiers", personne: etranger.id)
    assert_nil ignore["personne"]
    assert ignore["personne_ignoree"]
    assert_equal 2, titres(ignore).size, "le filtre ignoré ne restreint rien"
    assert_not_includes ignore["facettes"]["personnes"].map { _1["id"] }, etranger.id
  end

  test "sans_chats : ni le salon, ni les lignes de chat, ni les messages directs" do
    chat = salon(@verger)
    chat.update!(title: "Salon des pommiers")
    chat.recordable.lines.create!(creator: @autre, body: "Les pommiers au chat")
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ]).ping_messages.create!(creator: @autre, body: "Pommiers en direct")

    corps = chercher(q: "pommiers")
    assert_includes titres(corps), "Salon des pommiers"
    assert_equal 2, corps["conversations"].size

    corps = chercher(q: "pommiers", sans_chats: "1")
    assert_not_includes titres(corps), "Salon des pommiers"
    assert_equal [], corps["conversations"]
    assert corps["sans_chats"]
  end

  test "archives : l'archivé revient quand on le demande, jamais la corbeille" do
    poster(@verger, "Pommiers rangés").update!(status: "archived")
    poster(@verger, "Pommiers jetés").trash!
    poster(@verger, "Pommiers vivants")

    assert_equal [ "Pommiers vivants" ], titres(chercher(q: "pommiers"))
    corps = chercher(q: "pommiers", archives: "1")
    assert_equal [ "Pommiers rangés", "Pommiers vivants" ], titres(corps).sort
    assert corps["archives"]
  end

  test "outil chats : le salon et les conversations ; un autre outil écarte les conversations" do
    chat = salon(@verger)
    chat.update!(title: "Salon des pommiers")
    chat.recordable.lines.create!(creator: @autre, body: "Les pommiers au chat")
    poster(@verger, "Pommiers au tableau")

    corps = chercher(q: "pommiers", outil: "chats")
    assert_equal [ "Salon des pommiers" ], titres(corps)
    assert_equal 1, corps["conversations"].size
    assert_equal [], chercher(q: "pommiers", outil: "messages")["conversations"]
  end

  test "projets : restreint aux projets choisis (liste, virgules ou projet courant), jamais un projet fermé ou d'un autre hub" do
    bosc = projet("Bosc", membre: true)
    poster(@verger, "Pommiers du verger")
    poster(bosc, "Pommiers du bosc")
    ligne_de_chat(@verger, "Les pommiers du verger au chat")
    ligne_de_chat(bosc, "Les pommiers du bosc au chat")
    ferme = projet("Fermé", access: "invite_only")
    poster(ferme, "Pommiers fermés")
    ailleurs = projet("Ailleurs", membre: true, hub: hubs(:catalunya))
    poster(ailleurs, "Pommiers d'ailleurs")

    assert_equal [ "Pommiers du verger" ], titres(chercher(q: "pommiers", projets: [ @verger.id.to_s ]))
    corps = chercher(q: "pommiers", projets: "#{@verger.id},#{bosc.id}")
    assert_equal [ "Pommiers du bosc", "Pommiers du verger" ], titres(corps).sort
    assert_equal [ "Bosc", "Verger" ], corps["projets"].map { _1["name"] }.sort

    courant = chercher(q: "pommiers", portee: "current", projet: bosc.id, projets: @verger.id.to_s)
    assert_equal [ "Pommiers du bosc" ], titres(courant), "le projet courant remplace les puces, comme en v1"
    assert_equal [ "Les pommiers du bosc au chat" ], conversations(courant)

    # Un projet fermé (que je ne lis pas) ou d'un hub qui n'est pas dans ma recherche ne restreint rien et ne se nomme pas.
    corps = chercher(q: "pommiers", projets: "#{ferme.id}", hub_id: @hub.id)
    assert_equal [], corps["projets"]
    assert_not_includes titres(corps), "Pommiers fermés"
    assert_not_includes titres(chercher(q: "pommiers", projets: ailleurs.id.to_s, hub_id: @hub.id)), "Pommiers d'ailleurs"
  end

  test "restreindre à un projet écarte les messages directs, qui n'appartiennent à aucun" do
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ]).ping_messages.create!(creator: @autre, body: "Ping sur les pommiers")
    ligne_de_chat(@verger, "Chat sur les pommiers")

    assert_equal 2, chercher(q: "pommiers")["conversations"].size
    assert_equal [ "Chat sur les pommiers" ], conversations(chercher(q: "pommiers", projets: @verger.id.to_s))
  end

  test "un projet archivé reste une puce valable (on arrive de sa page), un gabarit ne remonte pas dans les projets trouvés" do
    archive = projet("Pommiers d'hier", membre: true)
    poster(archive, "Pommiers anciens")
    archive.update!(status: "archived")
    modele = projet("Pommiers modèle", membre: true, is_template: true)
    actif = projet("Pommiers actifs", membre: true)

    corps = chercher(q: "pommiers", projets: archive.id.to_s, archives: "1")
    assert_equal [ archive.id ], corps["projets"].map { _1["id"] }
    assert_equal [ "Pommiers anciens" ], titres(corps)
    assert_equal [ actif.id ], corps["projets_trouves"].map { _1["id"] }
    assert_not_includes corps["facettes"]["projets"].map { _1["id"] }, modele.id
  end

  test "projets trouvés : par le nom, avec la visibilité de la v1 (admin du hub : tout ; membre : ouverts et les siens)" do
    ouvert = projet("Pommiers ouverts", access: "all_access")
    mien = projet("Pommiers à moi", membre: true)
    ferme = projet("Pommiers fermés", access: "invite_only")
    corps = chercher(q: "pommiers")
    assert_equal [ "Pommiers ouverts", "Pommiers à moi" ], corps["projets_trouves"].map { _1["name"] }.sort
    assert_equal [ @hub.id ], corps["projets_trouves"].map { _1["hub_id"] }.uniq
    assert_not_includes corps["facettes"]["projets"].map { _1["name"] }, "Pommiers fermés", "la liste des puces suit la même règle"

    memberships(:one_wallonie).update_column(:role, "admin")
    assert_includes chercher(q: "pommiers")["projets_trouves"].map { _1["name"] }, "Pommiers fermés"
    assert ouvert && mien && ferme
  end

  test "projets et contacts ignorent les autres filtres, comme en v1" do
    projet("Pommiers du coin", membre: true)
    @hub.contacts.create!(kind: "person", first_name: "Pomme", last_name: "Exemple", email: "pomme@exemple.org")
    corps = chercher(q: "pomm", outil: "todos", sans_chats: "1", periode: "last_12_months", personne: @autre.id)
    assert_equal [ "Pommiers du coin" ], corps["projets_trouves"].map { _1["name"] }
    assert_equal [ "pomme@exemple.org" ], corps["contacts"].map { _1["email"] }
  end

  test "contacts : un jeton Bearer projecto seul n'en lit aucun, la session de l'écran les garde" do
    @hub.contacts.create!(kind: "person", first_name: "Pomme", last_name: "Exemple", email: "pomme@exemple.org")
    assert_equal [ "pomme@exemple.org" ], chercher(q: "pomme")["contacts"].map { _1["email"] }

    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: [ "projecto" ])
    get "/api/v1/my/search", params: { q: "pomme" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal [], JSON.parse(response.body)["my_search"]["contacts"]
  end

  test "contacts : ceux de mes hubs, nom ou e-mail, jamais ceux d'un hub dont je ne suis pas ; au plus 20 par hub" do
    @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    hubs(:catalunya).contacts.create!(kind: "person", first_name: "Joan", last_name: "Exemple", email: "joan@exemple.org")
    inconnu = Hub.create!(name: "Hub étranger", slug: "etranger-recherche")
    inconnu.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org")
    25.times { |i| @hub.contacts.create!(kind: "person", first_name: "Marc#{i}", last_name: "Exemple", email: "marc#{i}@exemple.org") }

    corps = chercher(q: "exemple")
    emails = corps["contacts"].map { _1["email"] }
    assert_includes emails, "joan@exemple.org", "un autre de mes hubs"
    assert_not_includes emails, "zoe@exemple.org", "un hub dont je ne suis pas membre"
    assert_equal 20, corps["contacts"].count { _1["hub_id"] == @hub.id }
    assert_equal %w[email hub_id id nom], corps["contacts"].first.keys.sort
    assert_equal [ "Pépinière Exemple" ], chercher(q: "pépinière")["contacts"].map { _1["nom"] }
    assert_equal [ hubs(:catalunya).id ], chercher(q: "exemple", hub_id: hubs(:catalunya).id)["contacts"].map { _1["hub_id"] }.uniq
  end

  test "conversations : une ligne de chat de mes projets, un message direct de MES conversations, avec un lien vers la Messagerie" do
    chat = salon(@verger)
    ligne = chat.recordable.lines.create!(creator: @autre, body: "On décide le sarrasin en deuxième rotation")
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    message = conversation.ping_messages.create!(creator: @autre, body: "Tu passes pour le sarrasin jeudi ?")

    corps = chercher(q: "sarrasin")
    chat_hit = corps["conversations"].find { _1["kind"] == "chat" }
    ping_hit = corps["conversations"].find { _1["kind"] == "ping" }
    assert_equal Messagerie::Liens.salon(chat, message: ligne.id, hub: @hub.id), chat_hit["url"]
    assert_equal Messagerie::Liens.direct(conversation, message: message.id, hub: @hub.id), ping_hit["url"]
    assert_equal "Ligne de chat", chat_hit["label"]
    assert_equal "Message direct", ping_hit["label"]
    assert_equal "Verger", chat_hit["lieu"].split(" · ").last
    assert_equal @autre.display_name, ping_hit["lieu"]
    assert_equal @autre.display_name, chat_hit["auteur"]
    assert_equal [ "sarrasin" ], chat_hit["extrait"].select { _1["trouve"] }.map { _1["texte"] }
    assert ping_hit["date"].present?
    assert_equal @hub.id, chat_hit["hub_id"]
  end

  test "conversations : jamais le chat d'un projet fermé, ni un message direct dont je ne suis pas, ni celui d'un autre hub, ni hors période" do
    ferme = projet("Fermé", access: "invite_only")
    ligne_de_chat(ferme, "sarrasin2027 du projet fermé")
    tiers = User.create!(email_address: "tiers-recherche@exemple.org", first_name: "Tim", last_name: "Tiers", password: "secret-secret-1")
    [ @autre, tiers ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ]).ping_messages.create!(creator: @autre, body: "sarrasin2027 entre nous")
    ailleurs = projet("Bosc", membre: true, hub: hubs(:catalunya))
    ligne_de_chat(ailleurs, "sarrasin2027 de Catalunya")
    ancien = ligne_de_chat(@verger, "sarrasin2027 d'il y a longtemps")
    ancien.update_columns(created_at: 2.years.ago)

    corps = chercher(q: "sarrasin2027")
    assert_equal [ "sarrasin2027 de Catalunya" ], conversations(corps), "mon autre hub y est, rien d'autre"
    assert_equal [ hubs(:catalunya).id ], corps["conversations"].map { _1["hub_id"] }
    assert_equal [ "sarrasin2027 de Catalunya" ], conversations(chercher(q: "sarrasin2027", hub_id: hubs(:catalunya).id))
    assert_equal [], conversations(chercher(q: "sarrasin2027", hub_id: @hub.id))
    assert_equal [ "sarrasin2027 d'il y a longtemps" ], conversations(chercher(q: "sarrasin2027", hub_id: @hub.id, periode: "all_time"))
  end

  test "conversations : au plus 50, les plus récentes d'abord" do
    chat = salon(@verger)
    55.times { |i| chat.recordable.lines.create!(creator: @autre, body: "sarrasin numéro #{i}").update_columns(created_at: (i + 1).minutes.ago) }
    corps = chercher(q: "sarrasin")
    assert_equal 50, corps["conversations"].size
    assert_equal "sarrasin numéro 0", conversations(corps).first
  end

  test "hub_id : un seul de mes hubs ; un hub dont je ne suis pas membre est ignoré (tous mes hubs)" do
    catalunya = hubs(:catalunya)
    poster(projet("Bosc", membre: true, hub: catalunya), "Pommiers catalans")
    poster(@verger, "Pommiers wallons")
    assert_equal [ "Pommiers catalans" ], titres(chercher(q: "pommiers", hub_id: catalunya.id))
    assert_equal catalunya.id, chercher(q: "pommiers", hub_id: catalunya.id)["hub_id"]
    assert_equal [ "Pommiers wallons" ], titres(chercher(q: "pommiers", hub_id: @hub.id))

    etranger = Hub.create!(name: "Hub étranger", slug: "etranger-recherche")
    corps = chercher(q: "pommiers", hub_id: etranger.id)
    assert_equal 2, titres(corps).size
    assert_nil corps["hub_id"]
    assert_not_includes corps["hubs"].map { _1["id"] }, etranger.id
  end

  test "facettes : les personnes et les projets de mes hubs cherchés seulement, rien sans terme" do
    catalunya = hubs(:catalunya)
    ailleurs = User.create!(email_address: "catalan-recherche@exemple.org", first_name: "Jordi", last_name: "Catalan", password: "secret-secret-1")
    catalunya.memberships.create!(user: ailleurs, role: "member")
    projet("Bosc", membre: true, hub: catalunya)

    assert_equal({ "personnes" => [], "projets" => [] }, chercher["facettes"])
    tous = chercher(q: "x")["facettes"]
    assert_includes tous["personnes"].map { _1["id"] }, ailleurs.id
    assert_equal %w[id name], tous["personnes"].first.keys.sort, "ni e-mail ni rien d'autre"
    wallon = chercher(q: "x", hub_id: @hub.id)["facettes"]
    assert_not_includes wallon["personnes"].map { _1["id"] }, ailleurs.id
    assert_includes wallon["projets"].map { _1["name"] }, "Verger"
    assert_not_includes wallon["projets"].map { _1["name"] }, "Bosc"
  end

  test "des paramètres forgés (tableaux, objets, ids absurdes) ne cassent rien" do
    get "/api/v1/my/search", params: { q: "pommiers", personne: [ "x" ], projets: { a: 1 }, hub_id: "1; DROP", portee: "current", projet: "zéro", sans_chats: "peut-être" }
    assert_response :success
    get "/api/v1/my/search", params: { q: "pommiers", projets: [ "1", "x", "-2", "99999999999999999999" ] }
    assert_response :success
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test-financio", scopes: %w[financio])
    get "/api/v1/my/search", params: { q: "pommiers" }, headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/search", params: { q: "pommiers" }
    assert_response :unauthorized
  end
end
