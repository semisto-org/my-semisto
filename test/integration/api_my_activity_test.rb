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

  def project(name, members: [ @me ], hub: @hub, access: "all_access")
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: access)
      ([ @other_one ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @other_one)
      p.install_tool!(kind: "todoset", creator: @other_one)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def root(project, type) = Recording.find_by!(bucket: project, recordable_type: type)

  def element(project, parent, recordable, title, il_y_a:, action: "created", actor: @me, details: nil)
    Current.set(user: actor, hub: project.hub) do
      r = Recording.compose!(bucket: project, creator: actor, parent: parent, recordable: recordable, title: title)
      Event.where(target: r).delete_all
      event(r, il_y_a: il_y_a, action: action, actor: actor, details: details)
      r
    end
  end

  def event(recording, il_y_a:, action: "updated", actor: @me, details: nil)
    Event.create!(bucket: recording.bucket, target: recording, actor: actor, action: action, details: details || {}).tap do |e|
      e.update_columns(created_at: il_y_a.ago)
    end
  end

  def read(**params)
    get "/api/v1/my/activity", params: params
    assert_response :success
    JSON.parse(response.body)["my_activity"]
  end

  def sentences(thread) = thread["days"].flat_map { |j| j["entries"].map { |e| e["sentence"] } }

  test "mes événements seulement, du plus récent au plus ancien, avec le silence, le contexte et le lien" do
    p = project("Verger des Sources")
    message = element(p, root(p, "MessageBoard"), Message.new, "Plan de plantation", il_y_a: 1.hour)
    element(p, root(p, "MessageBoard"), Message.new, "Écrit par une autre", il_y_a: 2.hours, actor: @other_one)
    list = element(p, root(p, "Todoset"), Todolist.new, "Chantier d'automne", il_y_a: 4.days)

    thread = read
    assert_equal [ Date.current.iso8601, 4.days.ago.to_date.iso8601 ], thread["days"].map { |j| j["date"] }
    assert thread["days"].first["today"]
    assert_equal 3, thread["days"].last["silence"]
    entry = thread["days"].first["entries"].sole
    assert_match "Plan de plantation", entry["sentence"]
    assert_equal "Verger des Sources", entry["context"]
    assert_equal({ "app" => "/projects/#{p.id}/messages/#{message.id}" }, entry["link"])
    assert_equal({ "app" => "/projects/#{p.id}/todolists/#{list.id}" }, thread["days"].last["entries"].sole["link"])
    assert_no_match(/Écrit par une autre/, sentences(thread).join)
    assert_nil thread["more_available"]
  end

  test "rien d'un projet sur invitation dont je ne suis plus membre, ni d'un autre hub" do
    closed = project("Projet fermé", access: "invite_only")
    element(closed, root(closed, "MessageBoard"), Message.new, "Secret d'avant", il_y_a: 1.hour)
    closed.project_memberships.where(user: @me).delete_all
    elsewhere = project("Autre hub", hub: hubs(:catalunya))
    element(elsewhere, root(elsewhere, "MessageBoard"), Message.new, "Hors du hub", il_y_a: 1.hour)
    open = project("Ouvert")
    element(open, root(open, "MessageBoard"), Message.new, "Visible", il_y_a: 1.hour)

    text = sentences(read).join(" ")
    assert_match "Visible", text
    assert_no_match(/Secret d'avant|Hors du hub/, text)
  end

  test "l'extrait d'un commentaire, et une fournée qui liste ses éléments avec leurs liens" do
    p = project("Pépinière")
    list = Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: p, creator: @me, parent: root(p, "Todoset"), recordable: Todolist.new, title: "Semis")
    end
    Event.where(target: list).delete_all
    t1 = element(p, list, Todo.new, "Semer les fèves", il_y_a: 3.minutes)
    t2 = element(p, list, Todo.new, "Repiquer les choux", il_y_a: 2.minutes)
    message = element(p, root(p, "MessageBoard"), Message.new, "Commande BRF", il_y_a: 2.hours)
    comment = Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: p, creator: @me, parent: message, recordable: Comment.new(body: "<p>On prend trois mètres cubes.</p>"))
    end
    event(message, il_y_a: 1.hour, action: "commented", details: { "comment_id" => comment.id })

    entries = read["days"].first["entries"]
    batch = entries.find { |e| e["elements"].any? }
    assert_nil batch["link"]
    expected = [ [ "Repiquer les choux", { "app" => "/projects/#{p.id}/todos/#{t2.id}" } ], [ "Semer les fèves", { "app" => "/projects/#{p.id}/todos/#{t1.id}" } ] ]
    assert_equal expected.sort_by(&:first), batch["elements"].map { |e| [ e["title"], e["link"] ] }.sort_by(&:first)
    assert(batch["elements"].none? { |e| e["checkmark"] })
    commented = entries.find { |e| e["excerpt"].present? }
    assert_equal "On prend trois mètres cubes.", commented["excerpt"]
  end

  test "q filtre sur le titre ou le projet ; un élément à la corbeille ne remonte pas" do
    orchard = project("Verger")
    vegetable_garden = project("Potager")
    element(orchard, root(orchard, "MessageBoard"), Message.new, "Taille des pommiers", il_y_a: 1.hour)
    element(vegetable_garden, root(vegetable_garden, "MessageBoard"), Message.new, "Paillage", il_y_a: 2.hours)
    discarded = element(vegetable_garden, root(vegetable_garden, "MessageBoard"), Message.new, "Brouillon jeté", il_y_a: 3.hours)
    discarded.update_column(:status, "trashed")

    assert_equal 1, sentences(read(q: "pommiers")).size
    assert_match "Paillage", sentences(read(q: "potager")).join
    assert_no_match(/Brouillon jeté/, sentences(read).join)
  end

  test "la tranche suivante reprend où l'autre s'arrête, sans doublon" do
    p = project("Grand fil")
    table = root(p, "MessageBoard")
    message = element(p, table, Message.new, "Le fil", il_y_a: 1.day)
    (MyActivity::PAGE_LIMIT + 5).times { |i| event(message, il_y_a: (i + 1).minutes, action: "updated") }

    first = read
    rest = first["more_available"]
    assert rest
    second = read(**rest.symbolize_keys)
    assert second["days"].any?
    ids = (first["days"] + second["days"]).flat_map { |j| j["entries"].map { |e| e["id"] } }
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
    p = project("Archives")
    list = element(p, root(p, "Todoset"), Todolist.new, "Vieille liste", il_y_a: 2.hours)
    list.update_column(:status, "archived")
    contact = Current.set(user: @me, hub: @hub) do
      Contact.create!(hub: @hub, kind: "person", first_name: "Bastien", last_name: "Exemple", email: "bastien@exemple.org")
    end
    Current.set(user: @me, hub: @hub) { contact.reload.recording.record_event!(actor: @me, action: "my_semisto.portal_enabled") }

    entries = read["days"].flat_map { |j| j["entries"] }
    assert_equal({ "app" => "/projects/#{p.id}/todolists/#{list.id}" }, entries.find { |e| e["sentence"].include?("Vieille liste") }["link"])
    record = entries.find { |e| e["context"] == "Annuaire" }
    assert_equal({ "app" => "/contacts/#{contact.id}" }, record["link"])
  end

  test "l'extrait d'un commentaire mis à la corbeille ne remonte pas" do
    p = project("Corbeille")
    message = element(p, root(p, "MessageBoard"), Message.new, "Annonce", il_y_a: 2.hours)
    comment = Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: p, creator: @me, parent: message, recordable: Comment.new(body: "<p>Texte retiré.</p>"))
    end
    event(message, il_y_a: 1.hour, action: "commented", details: { "comment_id" => comment.id })
    comment.update_column(:status, "trashed")

    assert(read["days"].flat_map { |j| j["entries"] }.none? { |e| e["excerpt"].to_s.include?("Texte retiré") })
  end

  test "un after_day démesuré ne fait pas tomber la tranche" do
    p = project("Curseur")
    element(p, root(p, "MessageBoard"), Message.new, "Un message", il_y_a: 1.hour)
    get "/api/v1/my/activity", params: { cursor_at: 1.day.from_now.iso8601, cursor_id: 999_999_999, after_day: "2" * 200 }
    assert_response :success
    refute JSON.parse(response.body).dig("my_activity", "days").first["more_available"]
  end
end
