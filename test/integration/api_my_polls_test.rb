require "test_helper"

# v2 : les Sondages des Outils d'équipe (`/api/v1/my/polls`), pour l'écran
# React `/app/tools/polls`. La règle de l'écran v1 (`PollsController`) :
# tout membre du hub lit ; clôturer, rouvrir et supprimer restent à l'auteur,
# aux admins du hub et à la coordination Academy ; rien d'un autre hub.
class ApiMyPollsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two) # simple membre de Wallonie
    @member.interface_grants.destroy_all
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def poll!(kind: "dates", author: @admin, hub: @hub, title: "Journée de greffe", closes_on: nil)
    rows = kind == "dates" ? [ { date: "2026-11-14", start_time: "09:00", end_time: "12:00" }, { date: "2026-11-15" } ] : [ { label: "Quel thème ?" }, { label: "Une remarque ?" } ]
    poll = hub.polls.new(created_by: author)
    assert poll.apply({ kind: kind, title: title, description: "Au verger", closes_on: closes_on }, rows: rows,
                      member_ids: (hub == @hub ? [ members(:two_member).id ] : []))
    poll
  end

  def read(path)
    get "/api/v1/my/#{path}"
    assert_response :success
    JSON.parse(response.body)
  end

  def write(verb, path, params = nil)
    send(verb, "/api/v1/my/#{path}", params: params, as: (params ? :json : nil), headers: { "Origin" => "http://www.example.com" })
  end

  def new_item(kind: "dates", items: [ { date: "2026-11-14", start_time: "09:00", end_time: "12:00" }, { date: "2026-11-15" } ], **other)
    { kind: kind, title: "Journée de greffe", description: "Au verger", closes_on: "", items: items,
      member_ids: [ members(:two_member).id ] }.merge(other)
  end

  test "la liste : les plus récents d'abord, sorte, état, lignes, échéance, réponses, liens" do
    old = poll!(kind: "questions", title: "Ton avis sur la saison")
    old.update_column(:created_at, 2.days.ago)
    new = poll!(closes_on: Date.current + 10)
    new.responses.new.record!(name: "Alice", values: { new.items.first.id => "yes" })
    sign_in(@member)

    l = read("polls")["polls"]
    assert_equal "2 sondages", l["account"]
    assert_equal({ "new_item" => "/app/tools/polls/new", "tools" => "/app/tools" }, l["actions"])
    assert_equal I18n.t("polls.subtitle"), l["subtitle"]
    assert_equal [ new.id, old.id ], l["polls"].map { |s| s["id"] }
    s = l["polls"].first
    assert_equal [ "dates", "Trouver une date", true, "Ouvert", "2 dates", 1, "1 réponse", "/app/tools/polls/#{new.id}" ],
                 s.values_at("kind", "kind_label", "opened", "state_label", "rows_label", "replies", "answers_label", "url")
    assert_match(/\Ajusqu'au /, s["until_date"])
    q = l["polls"].last
    assert_equal [ "Réponses libres", "2 questions", "Aucune réponse", nil ], q.values_at("kind_label", "rows_label", "answers_label", "until_date")
  end

  test "la fiche d'un sondage de dates : tableau Doodle, en tête, totaux, invités, lien public" do
    poll = poll!
    saturday, sunday = poll.items.to_a
    poll.responses.new.record!(name: "Alice", values: { saturday.id => "yes", sunday.id => "maybe" })
    poll.responses.new(member: members(:two_member)).record!(name: "Two", values: { saturday.id => "yes" })
    sign_in(@member)

    f = read("polls/#{poll.id}")["poll"]
    assert_equal [ "Journée de greffe", "Au verger", 2, "2 réponses", false ], f.values_at("title", "description", "replies", "answers_label", "manageable")
    assert_equal "http://www.example.com/poll/#{poll.token}", f["public_link"]
    assert_equal true, f["i_answered"], "Two a répondu : le bouton devient « Modifier ma réponse »"
    assert_equal "/app/tools/polls/#{poll.id}/edit", f["links"]["edit"]
    c1, c2 = f["dates"]["columns"]
    assert_equal [ saturday.id, "14 nov.", "09:00–12:00", true, 2, 0 ], c1.values_at("id", "date", "hours", "at_top", "yes", "maybe")
    assert_equal [ nil, false, 0, 1 ], c2.values_at("hours", "at_top", "yes", "maybe")
    assert c1["day"].present?
    assert_equal [ [ "Alice", %w[yes maybe] ], [ "Two", %w[yes no] ] ], f["dates"]["rows"].map { |r| [ r["name"], r["choice"] ] }
    assert_nil f["questions"]
    assert_equal [ { "id" => members(:two_member).id, "name" => "Two", "has_answered" => true } ], f["invitees"]
    assert_equal "Supprimer « Journée de greffe » ?", f["deletion"]["title"]
    assert_match(/Les 2 réponses reçues seront effacées/, f["deletion"]["impact"])
  end

  test "j_ai_repondu ne vaut que pour la personne connectée" do
    poll = poll!
    poll.responses.new(member: members(:two_member)).record!(name: "Two", values: { poll.items.first.id => "yes" })
    sign_in(@admin)
    assert_equal false, read("polls/#{poll.id}")["poll"]["i_answered"]
  end

  test "la fiche d'un sondage de questions : les réponses écrites, question par question" do
    poll = poll!(kind: "questions")
    theme, remark = poll.items.to_a
    poll.responses.new.record!(name: "Alice", values: { theme.id => "La greffe" })
    sign_in(@member)

    f = read("polls/#{poll.id}")["poll"]
    assert_nil f["dates"]
    assert_equal [ [ "Quel thème ?", [ [ "Alice", "La greffe" ] ] ], [ "Une remarque ?", [] ] ],
                 f["questions"].map { |q| [ q["label"], q["replies"].map { |r| [ r["name"], r["text"] ] } ] }
    assert_equal remark.id, f["questions"].last["id"]
  end

  test "un simple membre lit mais ne clôture, ne rouvre ni ne supprime le sondage d'un autre" do
    poll = poll!
    sign_in(@member)
    write(:post, "polls/#{poll.id}/close")
    assert_response :forbidden
    assert_equal "poll_managers_only", JSON.parse(response.body)["error"]["code"]
    write(:post, "polls/#{poll.id}/reopen")
    assert_response :forbidden
    assert_no_difference -> { Poll.count } do
      write(:delete, "polls/#{poll.id}")
    end
    assert_response :forbidden
    assert poll.reload.open?
  end

  test "l'auteur gère son sondage : clôturer, rouvrir (la date limite passée s'efface), supprimer" do
    poll = poll!(author: @member)
    sign_in(@member)
    assert read("polls/#{poll.id}")["poll"]["manageable"]

    write(:post, "polls/#{poll.id}/close")
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal [ false, "Clôturé" ], body["poll"].values_at("opened", "state_label")
    assert_equal "Sondage clôturé : il ne prend plus de réponses.", body["message"]

    poll.update_column(:closes_on, Date.current - 3)
    write(:post, "polls/#{poll.id}/reopen")
    assert_response :success
    assert JSON.parse(response.body)["poll"]["opened"]
    assert_nil poll.reload.closes_on

    assert_difference -> { Poll.count }, -1 do
      write(:delete, "polls/#{poll.id}")
    end
    assert_response :success
    assert_equal "Sondage « Journée de greffe » supprimé.", JSON.parse(response.body)["message"]
  end

  test "un admin du hub et la coordination Academy gèrent tous les sondages" do
    poll = poll!(author: @member)
    sign_in(@admin)
    assert read("polls/#{poll.id}")["poll"]["manageable"]
    write(:post, "polls/#{poll.id}/close")
    assert_response :success

    other = poll!
    InterfaceGrant.create!(user: @member, hub: @hub, interface: "academio", granted_by: @admin)
    sign_in(@member)
    assert read("polls/#{other.id}")["poll"]["manageable"]
    write(:post, "polls/#{other.id}/close")
    assert_response :success
  end

  test "rien d'un autre hub : ni dans la liste, ni par son id, ni par un geste" do
    elsewhere = poll!(hub: hubs(:catalunya), title: "Ailleurs")
    sign_in(@admin)
    assert_empty read("polls")["polls"]["polls"]
    get "/api/v1/my/polls/#{elsewhere.id}"
    assert_response :not_found
    write(:post, "polls/#{elsewhere.id}/close")
    assert_response :not_found
    assert_no_difference -> { Poll.count } do
      write(:delete, "polls/#{elsewhere.id}")
    end
    assert_response :not_found
  end

  test "une écriture par le cookie venue d'une autre origine est refusée" do
    poll = poll!
    sign_in(@admin)
    post "/api/v1/my/polls/#{poll.id}/close", headers: { "Origin" => "https://ailleurs.exemple.org" }
    assert_response :forbidden
    assert poll.reload.open?
  end

  test "un jeton sans le scope projecto ne lit pas les sondages" do
    poll!
    token = ApiToken.create!(user: @admin, hub: @hub, name: "Lentille seule", scopes: [ "academio" ])
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "academio") { |g| g.granted_by = @admin }
    get "/api/v1/my/polls", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body)["error"]["code"]
  end

  test "le formulaire d'un nouveau sondage : choisir la sorte, puis deux dates ou une question, les membres à inviter" do
    sign_in(@member)
    f = read("polls/new")["form"]
    assert_nil f["kind"], "sans sorte, la page propose de choisir"
    assert_equal [ [ "dates", "Trouver une date" ], [ "questions", "Réponses libres" ] ], f["kinds"].map { |k| [ k["key"], k["label"] ] }

    d = read("polls/new?kind=dates")["form"]
    assert_equal [ "dates", 2, nil ], [ d["kind"], d["rows"].size, d["id"] ]
    assert_equal "Les dates proposées", d["texts"]["rows"]
    assert_equal "Ajouter une date", d["texts"]["add"]
    assert_includes d["candidates"].map { |c| c["id"] }, members(:two_member).id
    assert_nil d["warning"]
    q = read("polls/new?kind=questions")["form"]
    assert_equal [ "questions", 1 ], [ q["kind"], q["rows"].size ]
  end

  test "tout membre crée un sondage : il en est l'auteur, ses dates et ses invités sont posés" do
    sign_in(@member)
    assert_difference -> { @hub.polls.count }, 1 do
      write(:post, "polls", new_item)
    end
    assert_response :created
    body = JSON.parse(response.body)
    poll = @hub.polls.find(body["poll"]["id"])
    assert_equal [ @member, "dates", 2, [ members(:two_member) ] ], [ poll.created_by, poll.kind, poll.items.count, poll.invited_members.to_a ]
    assert_equal "Sondage créé. Partage son lien !", body["message"]
    assert body["poll"]["manageable"], "l'auteur gère son sondage"
  end

  test "sans date, rien n'est créé et l'erreur est dite ; un invité d'un autre hub est ignoré" do
    sign_in(@member)
    assert_no_difference -> { Poll.count } do
      write(:post, "polls", new_item(items: [ { date: "" } ]))
    end
    assert_response :unprocessable_content
    assert_includes JSON.parse(response.body)["error"]["messages"].join, "au moins une date"

    foreign = Member.create!(email: "etranger@exemple.org", name: "Étranger")
    write(:post, "polls", new_item(member_ids: [ foreign.id ]))
    assert_response :created
    assert_empty @hub.polls.find(JSON.parse(response.body)["poll"]["id"]).invited_members
  end

  test "des lignes qui ne sont pas des objets sont refusées en 422 items_invalid, sans rien écrire" do
    sign_in(@member)
    assert_no_difference -> { Poll.count } do
      [ "texte", [ "2026-11-14" ], [ 1, 2 ] ].each do |items|
        write(:post, "polls", new_item(items: items))
        assert_response :unprocessable_content, items.inspect
        assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
      end
    end
    poll = poll!(author: @member)
    write(:patch, "polls/#{poll.id}", { title: "Piraté", items: "texte" })
    assert_response :unprocessable_content
    assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
    assert_equal [ "Journée de greffe", 2 ], [ poll.reload.title, poll.items.count ]
  end

  test "modifier : le formulaire rempli, l'avertissement quand des réponses existent, la sorte ne change pas" do
    poll = poll!(author: @member)
    saturday = poll.items.first
    poll.responses.new.record!(name: "Alice", values: { saturday.id => "yes" })
    sign_in(@member)

    f = read("polls/#{poll.id}/edit")["form"]
    assert_equal [ poll.id, "dates", "Journée de greffe", "Au verger" ], f.values_at("id", "kind", "title", "description")
    assert_equal [ [ saturday.id, "2026-11-14", "09:00", "12:00" ] ], f["rows"].first(1).map { |l| l.values_at("id", "date", "start", "finish") }
    assert_equal [ members(:two_member).id ], f["invitees"]
    assert_equal I18n.t("polls.form.answered_warning"), f["warning"]

    write(:patch, "polls/#{poll.id}", { title: "Greffe d'hiver", kind: "questions", items: [ { id: saturday.id, date: "2026-11-14" } ], member_ids: [] })
    assert_response :success
    assert_equal "Sondage enregistré.", JSON.parse(response.body)["message"]
    poll.reload
    assert_equal [ "Greffe d'hiver", "dates", 1 ], [ poll.title, poll.kind, poll.items.count ]
    assert_empty poll.invited_members
    assert_equal 1, poll.responses.count, "la date gardée garde ses réponses"
  end

  test "un simple membre ne modifie pas le sondage d'un autre ; la coordination Academy, si" do
    poll = poll!
    sign_in(@member)
    get "/api/v1/my/polls/#{poll.id}/edit"
    assert_response :forbidden
    write(:patch, "polls/#{poll.id}", { title: "Piraté" })
    assert_response :forbidden
    assert_equal "Journée de greffe", poll.reload.title

    InterfaceGrant.create!(user: @member, hub: @hub, interface: "academio", granted_by: @admin)
    write(:patch, "polls/#{poll.id}", { title: "Greffe" })
    assert_response :success
    assert_equal "Greffe", poll.reload.title
  end

  test "un sondage d'un autre hub ne se modifie pas (404)" do
    elsewhere = poll!(hub: hubs(:catalunya), title: "Ailleurs")
    sign_in(@admin)
    get "/api/v1/my/polls/#{elsewhere.id}/edit"
    assert_response :not_found
    write(:patch, "polls/#{elsewhere.id}", { title: "Piraté" })
    assert_response :not_found
    assert_equal "Ailleurs", elsewhere.reload.title
  end

  test "les routes sont publiées dans l'OpenAPI" do
    paths = OpenapiGenerator.call["paths"]
    assert_equal %w[get post], paths["/my/polls"].keys.sort
    assert_equal %w[delete get patch], paths["/my/polls/{id}"].keys.sort
    assert paths["/my/polls/new"]["get"]
    assert paths["/my/polls/{id}/edit"]["get"]
    assert paths["/my/polls/{id}/close"]["post"]
    assert paths["/my/polls/{id}/reopen"]["post"]
  end
end
