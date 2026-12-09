require "test_helper"

# v2, l'onglet « Activité » d'un projet (GET /api/v1/my/projects/:id/activity).
# Ce que ce banc gèle :
# - le fil est celui de la v1 : les journées du plus récent au plus ancien,
#   le silence entre deux journées, une ligne par objet touché avec qui et quoi,
#   le lien vers la page React de l'élément (`LienV2`), vers la v1 (/ouvrir) sinon ;
# - la pagination par curseur : la tranche suivante reprend où l'autre s'arrête,
#   sans doublon ni trou, et la journée coupée s'annonce comme une suite ;
# - un élément à la corbeille (ou sous un parent jeté) ne remonte pas ;
# - l'accès : projet sur invitation dont je ne suis pas, autre hub, corbeille,
#   gabarit, Builder : 404 ; un jeton sans `projecto` : 403 (avant la recherche) ;
#   sans session : 401 ;
# - le fil ne montre que ce projet-ci.
class ApiMyProjectActivityTest < ActionDispatch::IntegrationTest
  setup do
    # Midi, pour que « il y a une heure » tombe le même jour quelle que soit
    # l'heure du run (à 0 h 04 à Bruxelles, la veille).
    travel_to Time.zone.now.change(hour: 12)
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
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

  # Un élément et SON événement, à la date voulue. Les événements que la
  # création a pu poser d'elle-même sont retirés : le banc décide du fil.
  def element(projet, parent, recordable, titre, il_y_a:, action: "created", acteur: @autre)
    Current.set(user: acteur, hub: projet.hub) do
      r = Recording.compose!(bucket: projet, creator: acteur, parent: parent, recordable: recordable, title: titre)
      Event.where(target: r).delete_all
      evenement(r, il_y_a: il_y_a, action: action, acteur: acteur)
      r
    end
  end

  def evenement(recording, il_y_a:, action: "updated", acteur: @autre)
    Event.create!(bucket: recording.bucket, target: recording, actor: acteur, action: action).tap do |e|
      e.update_columns(created_at: il_y_a.ago)
    end
  end

  def lire(projet, **params)
    get "/api/v1/my/projects/#{projet.id}/activity", params: params
    assert_response :success
    JSON.parse(response.body)["project_activity"]
  end

  def vider(projet) = Event.where(bucket: projet).delete_all

  test "les journées du plus récent au plus ancien, avec le silence, qui et quoi par objet" do
    p = projet("Verger des Sources", access: "all_access")
    vider(p)
    tableau = racine(p, "MessageBoard")
    message = element(p, tableau, Message.new, "Plan de plantation", il_y_a: 1.hour)
    evenement(message, il_y_a: 50.minutes, action: "commented", acteur: @moi)
    liste = element(p, racine(p, "Todoset"), Todolist.new, "Chantier d'automne", il_y_a: 4.days)

    corps = lire(p)
    assert_equal "Verger des Sources", corps.dig("projet", "name")
    assert_equal({ "messages" => true, "taches" => true, "documents" => true }, corps["onglets"])
    jours = corps["jours"]
    assert_equal [ Date.current.iso8601, 4.days.ago.to_date.iso8601 ], jours.map { _1["date"] }
    assert_equal 0, jours.first["silence"]
    assert_equal 3, jours.second["silence"], "trois jours pleins sans rien entre les deux journées"
    assert_equal 2, jours.first["actifs"]

    ligne = jours.first["lignes"].find { _1["recording_id"] == message.id }
    assert_equal "objet", ligne["genre"]
    assert_equal "Plan de plantation", ligne["titre"]
    assert_equal({ "app" => "/projets/#{p.id}/messages/#{message.id}" }, ligne["lien"])
    assert_includes ligne["acteurs"], @moi.display_name
    assert_includes ligne["acteurs"], @autre.display_name
    assert ligne["resume"].present?

    tache = jours.second["lignes"].find { _1["recording_id"] == liste.id }
    assert_equal({ "app" => "/projets/#{p.id}/todolists/#{liste.id}" }, tache["lien"])
    assert_nil corps["suite"], "moins d'une tranche : pas de suite"
  end

  test "un geste sans objet (renommer le projet) se lit avec son acteur" do
    p = projet("Verger")
    vider(p)
    Event.create!(bucket: p, target: p, actor: @autre, action: "project_renamed")
    ligne = lire(p)["jours"].first["lignes"].sole
    assert_equal "geste", ligne["genre"]
    assert_equal @autre.display_name, ligne["acteur"]
    assert_includes ligne["texte"], "«\u00A0Verger\u00A0»", "des espaces insécables dans les guillemets"
    assert_not_includes ligne["texte"], "« "
    assert_not_includes ligne["texte"], "<span"
  end

  test "le fil ne montre que ce projet-ci" do
    p = projet("Verger")
    voisin = projet("Voisin")
    vider(p)
    vider(voisin)
    element(p, racine(p, "MessageBoard"), Message.new, "Ici", il_y_a: 1.hour)
    element(voisin, racine(voisin, "MessageBoard"), Message.new, "Ailleurs", il_y_a: 1.hour)
    titres = lire(p)["jours"].flat_map { _1["lignes"] }.map { _1["titre"] }
    assert_equal [ "Ici" ], titres
  end

  test "un élément à la corbeille, ou sous un parent jeté, ne remonte pas" do
    p = projet("Verger")
    vider(p)
    tableau = racine(p, "MessageBoard")
    element(p, tableau, Message.new, "Visible", il_y_a: 1.hour)
    element(p, tableau, Message.new, "Jeté", il_y_a: 2.hours).update_columns(status: "trashed")
    liste = element(p, racine(p, "Todoset"), Todolist.new, "Liste jetée", il_y_a: 3.hours)
    element(p, liste, Todo.new, "Tâche orpheline", il_y_a: 4.hours)
    liste.update_columns(status: "trashed")
    corps = lire(p)
    titres = corps["jours"].flat_map { _1["lignes"] }.map { _1["titre"] }
    assert_equal [ "Visible" ], titres
    assert_not_includes response.body, "Jeté"
    assert_not_includes response.body, "orpheline"
  end

  test "une journée dont tout est à la corbeille n'annonce personne d'actif" do
    p = projet("Verger")
    vider(p)
    tableau = racine(p, "MessageBoard")
    element(p, tableau, Message.new, "Visible", il_y_a: 1.hour)
    element(p, tableau, Message.new, "Jeté", il_y_a: 3.days).update_columns(status: "trashed")
    jours = lire(p)["jours"]
    vide = jours.find { _1["date"] == 3.days.ago.to_date.iso8601 }
    assert_empty vide["lignes"]
    assert_equal 0, vide["actifs"]
    assert_empty vide["personnes"]
    assert_equal 1, jours.first["actifs"]
  end

  test "un curseur répété ou illisible est ignoré, pas une erreur 500" do
    p = projet("Verger")
    vider(p)
    element(p, racine(p, "MessageBoard"), Message.new, "Visible", il_y_a: 1.hour)
    get "/api/v1/my/projects/#{p.id}/activity", params: { cursor_at: [ "x" ], cursor_id: [ "y" ], after_day: [ "z" ] }
    assert_response :success
    get "/api/v1/my/projects/#{p.id}/activity?cursor_at[]=x&cursor_id[]=1&after_day[]=2026-01-01"
    assert_response :success
    assert_equal [ "Visible" ], JSON.parse(response.body)["project_activity"]["jours"].flat_map { _1["lignes"] }.map { _1["titre"] }
  end

  test "la tranche suivante reprend au curseur, sans doublon ni trou" do
    p = projet("Verger")
    vider(p)
    tableau = racine(p, "MessageBoard")
    limite = ActivityController::PAGE_LIMIT
    # Un message par tranche de cinq minutes : la frontière tombe dans une journée.
    tous = (1..limite + 4).map { |i| element(p, tableau, Message.new, "Message #{i}", il_y_a: (i * 5).minutes) }

    premiere = lire(p)
    suite = premiere["suite"]
    assert suite, "une tranche pleine annonce une suite"
    assert_equal %w[after_day cursor_at cursor_id], suite.keys.sort

    seconde = lire(p, **suite.symbolize_keys)
    assert_nil seconde["suite"]
    ids = ->(corps) { corps["jours"].flat_map { _1["lignes"] }.filter_map { _1["recording_id"] } }
    a, b = ids.(premiere), ids.(seconde)
    assert_equal limite, a.size
    assert_empty a & b, "aucun doublon"
    assert_equal tous.map(&:id).sort, (a + b).sort, "aucun trou"
    if seconde["jours"].first["date"] == premiere["jours"].last["date"]
      assert seconde["jours"].first["suite"], "la journée coupée s'annonce comme une suite"
      assert_nil seconde["jours"].first["pointage"]
    end
  end

  test "projet sur invitation dont je ne suis pas : 404, comme le cadre v1" do
    ferme = projet("Standard fermé", membres: [])
    get "/api/v1/my/projects/#{ferme.id}/activity"
    assert_response :not_found
    assert_not_includes response.body, "Standard fermé"
  end

  test "projet tout le hub dont je ne suis pas membre : lisible" do
    ouvert = projet("Ouvert", membres: [], access: "all_access")
    assert_equal "Ouvert", lire(ouvert).dig("projet", "name")
  end

  test "projet d'un hub dont je ne suis pas membre : 404, même avec son X-Hub-Id" do
    ailleurs = hubs(:catalunya)
    ailleurs.memberships.find_or_create_by!(user: @autre) { _1.role = "admin" }
    p = projet("Secret", hub: ailleurs, membres: [], access: "all_access")
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{p.id}/activity"
    assert_response :not_found
    get "/api/v1/my/projects/#{p.id}/activity", headers: { "X-Hub-Id" => ailleurs.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Secret"
  end

  test "le projet se résout dans son hub, sans X-Hub-Id, s'il est l'un des miens" do
    ailleurs = hubs(:catalunya)
    assert @moi.memberships.exists?(hub: ailleurs)
    p = projet("Huerta", hub: ailleurs)
    assert_equal ailleurs.id, lire(p).dig("projet", "hub_id")
  end

  test "corbeille, gabarit, Builder : 404" do
    jete = projet("Jeté")
    jete.update_columns(status: "trashed")
    gabarit = projet("Gabarit")
    gabarit.update_columns(is_template: true)
    builder = projet("Builder")
    builder.update_columns(kind: "builder")
    [ jete, gabarit, builder ].each do |p|
      get "/api/v1/my/projects/#{p.id}/activity"
      assert_response :not_found, p.name
    end
  end

  test "un jeton sans projecto sur un id inexistant : 403, pas 404" do
    reset!
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/0/activity", headers: { "Authorization" => "Bearer #{jeton}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "sans session : 401" do
    p = projet("Verger")
    reset!
    get "/api/v1/my/projects/#{p.id}/activity"
    assert_response :unauthorized
  end
end
