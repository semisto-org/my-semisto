require "test_helper"

# v2, « Mon activité » (GET /api/v1/my/activity), d'après la v1 (#742).
# Ce que ce banc gèle :
# - le fil ne montre que MES événements, du hub courant, l'accès projet honoré
#   (un projet sur invitation dont je ne suis plus membre, un autre hub : rien) ;
# - les journées du plus récent au plus ancien, avec le silence entre elles ;
# - une phrase par sujet, son contexte (le projet), l'extrait d'un commentaire ;
# - une fournée de créations liste ses éléments, chacun avec son lien ;
# - le filtre `q` (titre ou projet) et la pagination par curseur, sans doublon ;
# - un élément à la corbeille ne remonte pas ; sans `projecto` : 403.
class ApiMyActivityTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.now.change(hour: 12)
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def projet(nom, membres: [ @moi ], hub: @hub, access: "all_access")
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: access)
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @autre)
      p.install_tool!(kind: "todoset", creator: @autre)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def racine(projet, type) = Recording.find_by!(bucket: projet, recordable_type: type)

  def element(projet, parent, recordable, titre, il_y_a:, action: "created", acteur: @moi, details: nil)
    Current.set(user: acteur, hub: projet.hub) do
      r = Recording.compose!(bucket: projet, creator: acteur, parent: parent, recordable: recordable, title: titre)
      Event.where(target: r).delete_all
      evenement(r, il_y_a: il_y_a, action: action, acteur: acteur, details: details)
      r
    end
  end

  def evenement(recording, il_y_a:, action: "updated", acteur: @moi, details: nil)
    Event.create!(bucket: recording.bucket, target: recording, actor: acteur, action: action, details: details || {}).tap do |e|
      e.update_columns(created_at: il_y_a.ago)
    end
  end

  def lire(**params)
    get "/api/v1/my/activity", params: params
    assert_response :success
    JSON.parse(response.body)["my_activity"]
  end

  def phrases(fil) = fil["jours"].flat_map { |j| j["entrees"].map { |e| e["phrase"] } }

  test "mes événements seulement, du plus récent au plus ancien, avec le silence, le contexte et le lien" do
    p = projet("Verger des Sources")
    message = element(p, racine(p, "MessageBoard"), Message.new, "Plan de plantation", il_y_a: 1.hour)
    element(p, racine(p, "MessageBoard"), Message.new, "Écrit par une autre", il_y_a: 2.hours, acteur: @autre)
    liste = element(p, racine(p, "Todoset"), Todolist.new, "Chantier d'automne", il_y_a: 4.days)

    fil = lire
    assert_equal [ Date.current.iso8601, 4.days.ago.to_date.iso8601 ], fil["jours"].map { |j| j["date"] }
    assert fil["jours"].first["aujourdhui"]
    assert_equal 3, fil["jours"].last["silence"]
    entree = fil["jours"].first["entrees"].sole
    assert_match "Plan de plantation", entree["phrase"]
    assert_equal "Verger des Sources", entree["contexte"]
    assert_equal({ "app" => "/projects/#{p.id}/messages/#{message.id}" }, entree["lien"])
    assert_equal({ "app" => "/projects/#{p.id}/todolists/#{liste.id}" }, fil["jours"].last["entrees"].sole["lien"])
    assert_no_match(/Écrit par une autre/, phrases(fil).join)
    assert_nil fil["suite"]
  end

  test "rien d'un projet sur invitation dont je ne suis plus membre, ni d'un autre hub" do
    ferme = projet("Projet fermé", access: "invite_only")
    element(ferme, racine(ferme, "MessageBoard"), Message.new, "Secret d'avant", il_y_a: 1.hour)
    ferme.project_memberships.where(user: @moi).delete_all
    ailleurs = projet("Autre hub", hub: hubs(:catalunya))
    element(ailleurs, racine(ailleurs, "MessageBoard"), Message.new, "Hors du hub", il_y_a: 1.hour)
    ouvert = projet("Ouvert")
    element(ouvert, racine(ouvert, "MessageBoard"), Message.new, "Visible", il_y_a: 1.hour)

    texte = phrases(lire).join(" ")
    assert_match "Visible", texte
    assert_no_match(/Secret d'avant|Hors du hub/, texte)
  end

  test "l'extrait d'un commentaire, et une fournée qui liste ses éléments avec leurs liens" do
    p = projet("Pépinière")
    liste = Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: p, creator: @moi, parent: racine(p, "Todoset"), recordable: Todolist.new, title: "Semis")
    end
    Event.where(target: liste).delete_all
    t1 = element(p, liste, Todo.new, "Semer les fèves", il_y_a: 3.minutes)
    t2 = element(p, liste, Todo.new, "Repiquer les choux", il_y_a: 2.minutes)
    message = element(p, racine(p, "MessageBoard"), Message.new, "Commande BRF", il_y_a: 2.hours)
    commentaire = Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: p, creator: @moi, parent: message, recordable: Comment.new(body: "<p>On prend trois mètres cubes.</p>"))
    end
    evenement(message, il_y_a: 1.hour, action: "commented", details: { "comment_id" => commentaire.id })

    entrees = lire["jours"].first["entrees"]
    fournee = entrees.find { |e| e["elements"].any? }
    assert_nil fournee["lien"]
    attendus = [ [ "Repiquer les choux", { "app" => "/projects/#{p.id}/todos/#{t2.id}" } ], [ "Semer les fèves", { "app" => "/projects/#{p.id}/todos/#{t1.id}" } ] ]
    assert_equal attendus.sort_by(&:first), fournee["elements"].map { |e| [ e["titre"], e["lien"] ] }.sort_by(&:first)
    assert(fournee["elements"].none? { |e| e["coche"] })
    commente = entrees.find { |e| e["extrait"].present? }
    assert_equal "On prend trois mètres cubes.", commente["extrait"]
  end

  test "q filtre sur le titre ou le projet ; un élément à la corbeille ne remonte pas" do
    verger = projet("Verger")
    potager = projet("Potager")
    element(verger, racine(verger, "MessageBoard"), Message.new, "Taille des pommiers", il_y_a: 1.hour)
    element(potager, racine(potager, "MessageBoard"), Message.new, "Paillage", il_y_a: 2.hours)
    jete = element(potager, racine(potager, "MessageBoard"), Message.new, "Brouillon jeté", il_y_a: 3.hours)
    jete.update_column(:status, "trashed")

    assert_equal 1, phrases(lire(q: "pommiers")).size
    assert_match "Paillage", phrases(lire(q: "potager")).join
    assert_no_match(/Brouillon jeté/, phrases(lire).join)
  end

  test "la tranche suivante reprend où l'autre s'arrête, sans doublon" do
    p = projet("Grand fil")
    tableau = racine(p, "MessageBoard")
    message = element(p, tableau, Message.new, "Le fil", il_y_a: 1.day)
    (MonActivite::PAGE_LIMIT + 5).times { |i| evenement(message, il_y_a: (i + 1).minutes, action: "updated") }

    premiere = lire
    suite = premiere["suite"]
    assert suite
    seconde = lire(**suite.symbolize_keys)
    assert seconde["jours"].any?
    ids = (premiere["jours"] + seconde["jours"]).flat_map { |j| j["entrees"].map { |e| e["id"] } }
    assert_equal ids.uniq, ids
  end

  test "un jeton sans projecto : 403 ; sans session : 401" do
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "sans-projecto", scopes: %w[academio])
    get "/api/v1/my/activity", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    delete session_path
    get "/api/v1/my/activity"
    assert_response :unauthorized
  end

  # Le lien est celui de l'écran React quand il existe (`LienV2`), sinon celui de
  # la frise v1 (`activity_item_path`), pas la porte /ouvrir : elle refuse un
  # élément archivé (404). La fiche d'un contact est clée par l'id du contact (`LienV2`).
  test "un élément archivé ouvre sa page React ; une fiche de l'annuaire mène à sa fiche React" do
    p = projet("Archives")
    liste = element(p, racine(p, "Todoset"), Todolist.new, "Vieille liste", il_y_a: 2.hours)
    liste.update_column(:status, "archived")
    contact = Current.set(user: @moi, hub: @hub) do
      Contact.create!(hub: @hub, kind: "person", first_name: "Bastien", last_name: "Exemple", email: "bastien@exemple.org")
    end
    Current.set(user: @moi, hub: @hub) { contact.reload.recording.record_event!(actor: @moi, action: "my_semisto.portal_enabled") }

    entrees = lire["jours"].flat_map { |j| j["entrees"] }
    assert_equal({ "app" => "/projects/#{p.id}/todolists/#{liste.id}" }, entrees.find { |e| e["phrase"].include?("Vieille liste") }["lien"])
    fiche = entrees.find { |e| e["contexte"] == "Annuaire" }
    assert_equal({ "app" => "/contacts/#{contact.id}" }, fiche["lien"])
  end

  test "l'extrait d'un commentaire mis à la corbeille ne remonte pas" do
    p = projet("Corbeille")
    message = element(p, racine(p, "MessageBoard"), Message.new, "Annonce", il_y_a: 2.hours)
    commentaire = Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: p, creator: @moi, parent: message, recordable: Comment.new(body: "<p>Texte retiré.</p>"))
    end
    evenement(message, il_y_a: 1.hour, action: "commented", details: { "comment_id" => commentaire.id })
    commentaire.update_column(:status, "trashed")

    assert(lire["jours"].flat_map { |j| j["entrees"] }.none? { |e| e["extrait"].to_s.include?("Texte retiré") })
  end

  test "un after_day démesuré ne fait pas tomber la tranche" do
    p = projet("Curseur")
    element(p, racine(p, "MessageBoard"), Message.new, "Un message", il_y_a: 1.hour)
    get "/api/v1/my/activity", params: { cursor_at: 1.day.from_now.iso8601, cursor_id: 999_999_999, after_day: "2" * 200 }
    assert_response :success
    refute JSON.parse(response.body).dig("my_activity", "jours").first["suite"]
  end
end
