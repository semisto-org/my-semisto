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
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def projet(name, membres: [ @me ], hub: @hub, access: "all_access")
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: access)
      ([ @other_one ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @other_one)
      p.install_tool!(kind: "todoset", creator: @other_one)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def racine(project, type) = Recording.find_by!(bucket: project, recordable_type: type)

  def element(project, parent, recordable, title, il_y_a:, action: "created", acteur: @me, details: nil)
    Current.set(user: acteur, hub: project.hub) do
      r = Recording.compose!(bucket: project, creator: acteur, parent: parent, recordable: recordable, title: title)
      Event.where(target: r).delete_all
      evenement(r, il_y_a: il_y_a, action: action, acteur: acteur, details: details)
      r
    end
  end

  def evenement(recording, il_y_a:, action: "updated", acteur: @me, details: nil)
    Event.create!(bucket: recording.bucket, target: recording, actor: acteur, action: action, details: details || {}).tap do |e|
      e.update_columns(created_at: il_y_a.ago)
    end
  end

  def read(**params)
    get "/api/v1/my/activity", params: params
    assert_response :success
    JSON.parse(response.body)["my_activity"]
  end

  def sentences(thread) = thread["jours"].flat_map { |j| j["entrees"].map { |e| e["phrase"] } }

  test "mes événements seulement, du plus récent au plus ancien, avec le silence, le contexte et le lien" do
    p = projet("Verger des Sources")
    message = element(p, racine(p, "MessageBoard"), Message.new, "Plan de plantation", il_y_a: 1.hour)
    element(p, racine(p, "MessageBoard"), Message.new, "Écrit par une autre", il_y_a: 2.hours, acteur: @other_one)
    list = element(p, racine(p, "Todoset"), Todolist.new, "Chantier d'automne", il_y_a: 4.days)

    thread = read
    assert_equal [ Date.current.iso8601, 4.days.ago.to_date.iso8601 ], thread["jours"].map { |j| j["date"] }
    assert thread["jours"].first["aujourdhui"]
    assert_equal 3, thread["jours"].last["silence"]
    entry = thread["jours"].first["entrees"].sole
    assert_match "Plan de plantation", entry["phrase"]
    assert_equal "Verger des Sources", entry["contexte"]
    assert_equal({ "app" => "/projects/#{p.id}/messages/#{message.id}" }, entry["lien"])
    assert_equal({ "app" => "/projects/#{p.id}/todolists/#{list.id}" }, thread["jours"].last["entrees"].sole["lien"])
    assert_no_match(/Écrit par une autre/, sentences(thread).join)
    assert_nil thread["suite"]
  end

  test "rien d'un projet sur invitation dont je ne suis plus membre, ni d'un autre hub" do
    closed = projet("Projet fermé", access: "invite_only")
    element(closed, racine(closed, "MessageBoard"), Message.new, "Secret d'avant", il_y_a: 1.hour)
    closed.project_memberships.where(user: @me).delete_all
    elsewhere = projet("Autre hub", hub: hubs(:catalunya))
    element(elsewhere, racine(elsewhere, "MessageBoard"), Message.new, "Hors du hub", il_y_a: 1.hour)
    open = projet("Ouvert")
    element(open, racine(open, "MessageBoard"), Message.new, "Visible", il_y_a: 1.hour)

    text = sentences(read).join(" ")
    assert_match "Visible", text
    assert_no_match(/Secret d'avant|Hors du hub/, text)
  end

  test "l'extrait d'un commentaire, et une fournée qui liste ses éléments avec leurs liens" do
    p = projet("Pépinière")
    list = Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: p, creator: @me, parent: racine(p, "Todoset"), recordable: Todolist.new, title: "Semis")
    end
    Event.where(target: list).delete_all
    t1 = element(p, list, Todo.new, "Semer les fèves", il_y_a: 3.minutes)
    t2 = element(p, list, Todo.new, "Repiquer les choux", il_y_a: 2.minutes)
    message = element(p, racine(p, "MessageBoard"), Message.new, "Commande BRF", il_y_a: 2.hours)
    comment = Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: p, creator: @me, parent: message, recordable: Comment.new(body: "<p>On prend trois mètres cubes.</p>"))
    end
    evenement(message, il_y_a: 1.hour, action: "commented", details: { "comment_id" => comment.id })

    entries = read["jours"].first["entrees"]
    batch = entries.find { |e| e["elements"].any? }
    assert_nil batch["lien"]
    expected = [ [ "Repiquer les choux", { "app" => "/projects/#{p.id}/todos/#{t2.id}" } ], [ "Semer les fèves", { "app" => "/projects/#{p.id}/todos/#{t1.id}" } ] ]
    assert_equal expected.sort_by(&:first), batch["elements"].map { |e| [ e["titre"], e["lien"] ] }.sort_by(&:first)
    assert(batch["elements"].none? { |e| e["coche"] })
    commented = entries.find { |e| e["extrait"].present? }
    assert_equal "On prend trois mètres cubes.", commented["extrait"]
  end

  test "q filtre sur le titre ou le projet ; un élément à la corbeille ne remonte pas" do
    orchard = projet("Verger")
    vegetable_garden = projet("Potager")
    element(orchard, racine(orchard, "MessageBoard"), Message.new, "Taille des pommiers", il_y_a: 1.hour)
    element(vegetable_garden, racine(vegetable_garden, "MessageBoard"), Message.new, "Paillage", il_y_a: 2.hours)
    discarded = element(vegetable_garden, racine(vegetable_garden, "MessageBoard"), Message.new, "Brouillon jeté", il_y_a: 3.hours)
    discarded.update_column(:status, "trashed")

    assert_equal 1, sentences(read(q: "pommiers")).size
    assert_match "Paillage", sentences(read(q: "potager")).join
    assert_no_match(/Brouillon jeté/, sentences(read).join)
  end

  test "la tranche suivante reprend où l'autre s'arrête, sans doublon" do
    p = projet("Grand fil")
    table = racine(p, "MessageBoard")
    message = element(p, table, Message.new, "Le fil", il_y_a: 1.day)
    (MyActivity::PAGE_LIMIT + 5).times { |i| evenement(message, il_y_a: (i + 1).minutes, action: "updated") }

    first = read
    rest = first["suite"]
    assert rest
    second = read(**rest.symbolize_keys)
    assert second["jours"].any?
    ids = (first["jours"] + second["jours"]).flat_map { |j| j["entrees"].map { |e| e["id"] } }
    assert_equal ids.uniq, ids
  end

  test "un jeton sans projecto : 403 ; sans session : 401" do
    token = ApiToken.create!(user: @me, hub: @hub, name: "sans-projecto", scopes: %w[academio])
    get "/api/v1/my/activity", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    delete session_path
    get "/api/v1/my/activity"
    assert_response :unauthorized
  end

  # Le lien est celui de l'écran React quand il existe (`LinkV2`), sinon celui de
  # la frise v1 (`activity_item_path`), pas la porte /ouvrir : elle refuse un
  # élément archivé (404). La fiche d'un contact est clée par l'id du contact (`LinkV2`).
  test "un élément archivé ouvre sa page React ; une fiche de l'annuaire mène à sa fiche React" do
    p = projet("Archives")
    list = element(p, racine(p, "Todoset"), Todolist.new, "Vieille liste", il_y_a: 2.hours)
    list.update_column(:status, "archived")
    contact = Current.set(user: @me, hub: @hub) do
      Contact.create!(hub: @hub, kind: "person", first_name: "Bastien", last_name: "Exemple", email: "bastien@exemple.org")
    end
    Current.set(user: @me, hub: @hub) { contact.reload.recording.record_event!(actor: @me, action: "my_semisto.portal_enabled") }

    entries = read["jours"].flat_map { |j| j["entrees"] }
    assert_equal({ "app" => "/projects/#{p.id}/todolists/#{list.id}" }, entries.find { |e| e["phrase"].include?("Vieille liste") }["lien"])
    record = entries.find { |e| e["contexte"] == "Annuaire" }
    assert_equal({ "app" => "/contacts/#{contact.id}" }, record["lien"])
  end

  test "l'extrait d'un commentaire mis à la corbeille ne remonte pas" do
    p = projet("Corbeille")
    message = element(p, racine(p, "MessageBoard"), Message.new, "Annonce", il_y_a: 2.hours)
    comment = Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: p, creator: @me, parent: message, recordable: Comment.new(body: "<p>Texte retiré.</p>"))
    end
    evenement(message, il_y_a: 1.hour, action: "commented", details: { "comment_id" => comment.id })
    comment.update_column(:status, "trashed")

    assert(read["jours"].flat_map { |j| j["entrees"] }.none? { |e| e["extrait"].to_s.include?("Texte retiré") })
  end

  test "un after_day démesuré ne fait pas tomber la tranche" do
    p = projet("Curseur")
    element(p, racine(p, "MessageBoard"), Message.new, "Un message", il_y_a: 1.hour)
    get "/api/v1/my/activity", params: { cursor_at: 1.day.from_now.iso8601, cursor_id: 999_999_999, after_day: "2" * 200 }
    assert_response :success
    refute JSON.parse(response.body).dig("my_activity", "jours").first["suite"]
  end
end
