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
# - plusieurs tableaux : tous listés, `tableau` choisit parmi eux ;
# - sans session, 401 ; un jeton sans `projecto`, 403.
class ApiMyProjectMessagesTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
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

  def poster(projet, titre, corps: "Rendez-vous samedi au verger.", auteur: @autre, categorie: nil, il_y_a: 0)
    Current.set(user: auteur, hub: projet.hub) do
      tableau = Recording.where(bucket: projet, recordable_type: "MessageBoard").order(:id).first!
      r = Recording.compose!(bucket: projet, creator: auteur, parent: tableau, recordable: Message.new, title: titre)
      r.recordable.update!(body: corps)
      r.recordable.categorize!(categorie) if categorie
      r.update_columns(created_at: il_y_a.days.ago)
      r
    end
  end

  def commenter(message, texte = "Merci !")
    Current.set(user: @autre, hub: message.bucket.hub) do
      Recording.compose!(bucket: message.bucket, creator: @autre, parent: message, recordable: Comment.new(body: texte))
    end
  end

  def lire(projet)
    get "/api/v1/my/projects/#{projet.id}/messages"
    assert_response :success
    JSON.parse(response.body)["project_messages"]
  end

  test "un membre lit le tableau : catégorie, auteur, extrait, commentaires, épinglés en tête" do
    verger = projet("Verger")
    MessageCategory.seed_defaults!(verger)
    annonce = MessageCategory.where(bucket: verger).ordered.first
    ancien = poster(verger, "Ancien", il_y_a: 5)
    recent = poster(verger, "Récent", categorie: annonce, il_y_a: 1)
    commenter(recent)
    commenter(recent, "Je viens.")
    epingle = poster(verger, "Épinglé", il_y_a: 10)
    Current.set(user: @autre, hub: @hub) { epingle.recordable.pin!(actor: @autre) }

    corps = lire(verger)
    assert_equal verger.name, corps.dig("projet", "name")
    assert corps.dig("projet", "writable")
    assert_equal @tableau.id, corps.dig("tableau", "id")
    assert_equal [ epingle.id, recent.id, ancien.id ], corps["messages"].map { _1["id"] }
    ligne = corps["messages"].find { _1["id"] == recent.id }
    assert_equal annonce.label, ligne.dig("category", "label")
    assert_equal annonce.id, ligne.dig("category", "id")
    assert_equal @autre.display_name, ligne.dig("auteur", "name")
    assert_equal "Rendez-vous samedi au verger.", ligne["extrait"]
    assert_equal 2, ligne["commentaires"]
    assert_not ligne["lu"]
    assert corps["messages"].first["epingle"]
    assert_includes corps["categories"].map { _1["id"] }, annonce.id
  end

  test "le projet se résout dans son hub, sans X-Hub-Id, s'il est l'un des miens" do
    ailleurs = hubs(:catalunya)
    assert @moi.memberships.exists?(hub: ailleurs)
    p = projet("Huerta", hub: ailleurs)
    poster(p, "Hola")
    corps = lire(p)
    assert_equal ailleurs.id, corps.dig("projet", "hub_id")
    assert_equal [ "Hola" ], corps["messages"].map { _1["title"] }
  end

  test "projet sur invitation dont je ne suis pas : lecture seule, comme l'écran v1" do
    p = projet("Standard fermé", membres: [])
    poster(p, "Compte rendu")
    corps = lire(p)
    assert_not corps.dig("projet", "writable"), "lu sans être écrit : pas de « Nouveau message »"
    assert_equal [ "Compte rendu" ], corps["messages"].map { _1["title"] }
  end

  test "session Academy sur invitation dont je ne suis pas : refusée" do
    p = projet("Session fermée", membres: [], kind: "academy")
    poster(p, "Coordination")
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
    assert_not_includes response.body, "Coordination"
  end

  test "projet archivé : lisible, et toujours écrivable comme en v1 (seul le chat se fige)" do
    p = projet("Ancien chantier")
    p.update_columns(status: "archived")
    corps = lire(p)
    assert corps.dig("projet", "archived")
    assert corps.dig("projet", "writable")
  end

  test "un gabarit : 404" do
    p = projet("Gabarit")
    p.update_columns(is_template: true)
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
  end

  def brouillon(auteur, tableau, titre, il_y_a: 0, publish_at: nil)
    d = Draft.create!(user: auteur, hub: tableau.bucket.hub, kind: "message", title: titre,
                      body: "Texte de #{titre}", message_board_recording: tableau, publish_at: publish_at)
    d.update_columns(updated_at: il_y_a.days.ago)
    d
  end

  test "Continuer la rédaction : mes brouillons de ce tableau, le plus récent d'abord, jamais ceux d'un autre" do
    p = projet("Verger")
    ancien = brouillon(@moi, @tableau, "Ancien jet", il_y_a: 3)
    programme = brouillon(@moi, @tableau, "Programmé", publish_at: 2.days.from_now)
    brouillon(@autre, @tableau, "Celui de Julie")
    corps = lire(p)
    assert_equal [ programme.id, ancien.id ], corps["brouillons"].map { _1["id"] }
    assert_not_includes response.body, "Celui de Julie"
    ligne = corps["brouillons"].first
    assert_equal "Programmé", ligne["title"]
    assert ligne["publish_at"]
    assert_equal "Texte de Programmé", ligne["extrait"]
  end

  test "deux tableaux : tous listés, le premier par défaut, `tableau` choisit, un autre id répond 404" do
    p = projet("Verger")
    premier = @tableau
    second = Current.set(user: @autre, hub: @hub) { p.install_tool!(kind: "message_board", name: "Annonces", creator: @autre).root_recording }
    poster(p, "Sur le premier")
    Current.set(user: @autre, hub: @hub) do
      r = Recording.compose!(bucket: p, creator: @autre, parent: second, recordable: Message.new, title: "Sur le second")
      r.recordable.update!(body: "Bonjour")
    end
    corps = lire(p)
    assert_equal [ premier.id, second.id ], corps["tableaux"].map { _1["id"] }
    assert_equal premier.id, corps.dig("tableau", "id")
    assert_equal [ "Sur le premier" ], corps["messages"].map { _1["title"] }

    get "/api/v1/my/projects/#{p.id}/messages", params: { tableau: second.id }
    corps = JSON.parse(response.body)["project_messages"]
    assert_equal second.id, corps.dig("tableau", "id")
    assert_equal [ "Sur le second" ], corps["messages"].map { _1["title"] }

    autre = projet("Ailleurs")
    get "/api/v1/my/projects/#{p.id}/messages", params: { tableau: Recording.find_by!(bucket: autre, recordable_type: "MessageBoard").id }
    assert_response :not_found
  end

  test "un jeton Bearer sans le scope projecto : 403" do
    p = projet("Verger")
    reset!
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/#{p.id}/messages", headers: { "Authorization" => "Bearer #{jeton}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "projet d'un hub dont je ne suis pas membre : 404, même avec son X-Hub-Id" do
    ailleurs = hubs(:catalunya)
    ailleurs.memberships.find_or_create_by!(user: @autre) { _1.role = "admin" }
    p = projet("Secret", hub: ailleurs, membres: [])
    poster(p, "Confidentiel")
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
    get "/api/v1/my/projects/#{p.id}/messages", headers: { "X-Hub-Id" => ailleurs.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Confidentiel"
  end

  test "un projet à la corbeille : 404" do
    p = projet("Jeté")
    p.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :not_found
  end

  test "sans tableau de messages : liste vide, sans catégorie" do
    p = Current.set(user: @autre, hub: @hub) do
      Project.create!(hub: @hub, name: "Sans outil", kind: "circle", creator: @autre, access: "all_access")
    end
    corps = lire(p)
    assert_nil corps["tableau"]
    assert_empty corps["messages"]
    assert_empty corps["categories"]
  end

  test "un message mis à la corbeille ne remonte pas" do
    p = projet("Verger")
    jete = poster(p, "Brouillon jeté")
    jete.update_columns(status: "trashed")
    assert_empty lire(p)["messages"]
  end

  test "sans session : 401" do
    p = projet("Verger")
    reset! # une nouvelle session de test, sans cookie
    get "/api/v1/my/projects/#{p.id}/messages"
    assert_response :unauthorized
  end

  test "Nouveau message : la porte pose le hub du tableau puis ouvre la rédaction v1" do
    p = projet("Huerta", hub: hubs(:catalunya))
    get "/ouvrir/nouveau_message/#{@tableau.id}"
    assert_redirected_to "/message_boards/#{@tableau.id}/messages/new"
    assert_equal p.hub_id, session[:hub_id]
    message = poster(p, "Pas un tableau")
    get "/ouvrir/nouveau_message/#{message.id}"
    assert_response :not_found
  end

  test "Nouveau message : 404 pour un tableau en lecture seule, d'un autre hub, ou jeté" do
    projet("Lu seulement", membres: [])
    get "/ouvrir/nouveau_message/#{@tableau.id}"
    assert_response :not_found

    ailleurs = hubs(:catalunya)
    projet("Huerta", hub: ailleurs)
    etranger = @tableau
    memberships(:one_catalunya).delete
    get "/ouvrir/nouveau_message/#{etranger.id}"
    assert_response :not_found

    projet("Verger")
    @tableau.update_columns(status: "trashed")
    get "/ouvrir/nouveau_message/#{@tableau.id}"
    assert_response :not_found
  end

  test "Continuer la rédaction : la porte pose le hub du brouillon, jamais celui d'un autre" do
    projet("Huerta", hub: hubs(:catalunya))
    mien = brouillon(@moi, @tableau, "Le mien")
    sien = brouillon(@autre, @tableau, "Le sien")
    get "/ouvrir/brouillon/#{mien.id}"
    assert_redirected_to "/drafts/#{mien.id}/edit"
    assert_equal hubs(:catalunya).id, session[:hub_id]
    get "/ouvrir/brouillon/#{sien.id}"
    assert_response :not_found
  end

  # ── Racines d'outil, 1/3 : « Trier par… » et « Filtrer… » du tableau (v1 message_boards#show) ──

  def lire_avec(projet, **params)
    get "/api/v1/my/projects/#{projet.id}/messages", params: params
    assert_response :success
    JSON.parse(response.body)["project_messages"]["messages"]
  end

  test "tri : le plus récent par défaut, `latest_comment` remonte le fil vivant, `alpha` ignore casse et accents ; un tri inconnu retombe sur le défaut" do
    verger = projet("Verger")
    mars = poster(verger, "Compte-rendu de mars", il_y_a: 30)
    note = poster(verger, "Note de service", il_y_a: 1)
    commenter(mars, "Toujours d'actualité ?")
    assert_equal [ note.id, mars.id ], lire_avec(verger).map { _1["id"] }
    assert_equal [ mars.id, note.id ], lire_avec(verger, tri: "latest_comment").map { _1["id"] }, "le vieux message vient d'être commenté : il est vivant"
    assert_equal [ note.id, mars.id ], lire_avec(verger, tri: "n-importe-quoi").map { _1["id"] }

    zebre = poster(verger, "Zèbre", il_y_a: 3)
    emondage = poster(verger, "Émondage", il_y_a: 4)
    atelier = poster(verger, "atelier taille", il_y_a: 5)
    alpha = lire_avec(verger, tri: "alpha").map { _1["id"] }
    assert_equal [ atelier.id, mars.id, emondage.id, note.id, zebre.id ], alpha, "sans LOWER ni unaccent, « Zèbre » passerait avant « atelier »"
  end

  test "tri : les épinglés restent en tête quel que soit le tri, les autres suivent le tri" do
    verger = projet("Verger")
    a = poster(verger, "Alpha", il_y_a: 5)
    z = poster(verger, "Zèbre", il_y_a: 1)
    epingle = poster(verger, "Épinglé tardif", il_y_a: 9)
    Current.set(user: @autre, hub: @hub) { epingle.recordable.pin!(actor: @autre) }
    assert_equal [ epingle.id, a.id, z.id ], lire_avec(verger, tri: "alpha").map { _1["id"] }
    assert_equal [ epingle.id, z.id, a.id ], lire_avec(verger).map { _1["id"] }
  end

  test "q : le titre ET le corps, accents ignorés, épinglés compris ; un texte vide ne filtre rien" do
    verger = projet("Verger")
    meteo = poster(verger, "Point météo", corps: "Trois semaines sans pluie")
    paillage = poster(verger, "Commande de paillage", corps: "Vingt mètres cubes")
    epingle = poster(verger, "Règles du chantier", corps: "Le météo-sensible passe avant")
    Current.set(user: @autre, hub: @hub) { epingle.recordable.pin!(actor: @autre) }
    assert_equal [ epingle.id, meteo.id ], lire_avec(verger, q: "meteo").map { _1["id"] }, "personne ne tape les accents ; l'épinglé qui correspond reste en tête"
    assert_equal [ paillage.id ], lire_avec(verger, q: "mètres cubes").map { _1["id"] }, "une phrase du corps"
    assert_empty lire_avec(verger, q: "introuvable")
    assert_equal 3, lire_avec(verger, q: "   ").size
    assert_equal 3, lire_avec(verger, q: [ "x" ]).size, "un q forgé en tableau est ignoré : pas de 500, pas de filtre"
  end

  test "q et tri se composent, et ne sortent jamais du tableau demandé ni du projet" do
    verger = projet("Verger")
    poster(verger, "Zèbre", corps: "atelier")
    atelier = poster(verger, "atelier", il_y_a: 2)
    ailleurs = projet("Autre")
    poster(ailleurs, "atelier d'ailleurs")
    zebre = Recording.find_by!(bucket: verger, title: "Zèbre")
    assert_equal [ atelier.id, zebre.id ], lire_avec(verger, q: "atelier", tri: "alpha").map { _1["id"] }, "« atelier » (titre) puis « Zèbre » (corps), filtré ET trié"
    assert_not_includes lire_avec(verger, q: "atelier").map { _1["title"] }, "atelier d'ailleurs", "le message d'un autre projet ne remonte jamais"
  end
end
