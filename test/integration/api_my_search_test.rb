require "test_helper"

# v2, la recherche de la couche perso (GET /api/v1/my/search). Ce que ce banc gèle :
# - tous mes hubs, chaque ligne avec son hub, son type, son projet, sa date ;
# - la règle d'accès de la v1, hub par hub (`visible_to`) : jamais le projet sur
#   invitation d'un autre, jamais une session Academy fermée, jamais un autre
#   hub, jamais la corbeille ni `builder_notes` ;
# - les facettes simples (outil, tri, période) et l'extrait surligné ;
# - 401 sans session.
class ApiMySearchTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update!(role: "member") # un admin du hub voit tout le hub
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

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/search", params: { q: "pommiers" }
    assert_response :unauthorized
  end
end
