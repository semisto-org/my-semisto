require "test_helper"

# v2, l'onglet « Messages » d'un projet (GET /api/v1/my/projects/:id/messages).
# Ce que ce banc gèle :
# - le membre lit le tableau : catégories, titre, auteur, date, extrait,
#   nombre de commentaires, épinglés d'abord, puis du plus récent au plus ancien ;
# - le projet se résout dans SON hub, sans X-Hub-Id, s'il est l'un des miens ;
# - un projet sur invitation dont je ne suis pas se LIT en lecture seule (comme
#   l'écran v1), une session Academy fermée est refusée (404) ;
# - un projet archivé ne s'écrit pas ; un projet d'un autre hub, 404 ;
# - sans session, 401.
class ApiMyProjectMessagesTest < ActionDispatch::IntegrationTest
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

  def poster(projet, titre, corps: "Rendez-vous samedi au verger.", auteur: @autre, categorie: nil, il_y_a: 0)
    Current.set(user: auteur, hub: projet.hub) do
      tableau = Recording.find_by!(bucket: projet, recordable_type: "MessageBoard")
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

  test "projet archivé : lisible, jamais écrivable" do
    p = projet("Ancien chantier")
    p.update_columns(status: "archived")
    assert_not lire(p).dig("projet", "writable")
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
end
