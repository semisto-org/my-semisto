require "test_helper"

# v2: the « Rétrospective » tool of a project
# (`GET /api/v1/my/projects/:id/retrospectives` and `.../retrospectives/:id`),
# twin of the v1 screens `retrospective_boards#show`, `retrospectives#new` and
# `retrospectives#show`. What this bench freezes:
# - the matter of the v1 screens: the list newest first with its kind, date,
#   facilitator, sticky note and action counts; one retro with every field of
#   the template, its steps (observations only for a follow-up), its notes,
#   votes and actions; the thread under it (comments, boosts, who is
#   notified), as under every recording;
# - who reads: a member, a reader of an invite-only project (read only, no
#   people offered), never another hub, never a project without the tool;
# - the gestures go through the existing doors with the screen's cookie, and
#   a reader is refused there.
class ApiMyProjectRetrospectivesTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com".freeze

  setup do
    @me = users(:one)
    @other = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # a hub admin writes everywhere
    @project, @board = project("Forêt comestible d'Erpent", member: true)
    sign_in_as @me
  end

  def backstage(&) = Current.set(session: nil, user: @other, &)

  def project(name, member: false, hub: @hub, **attrs)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other, **attrs)
      p.project_memberships.create!(user: @me) if member
      p.project_memberships.create!(user: @other)
      [ p, p.install_tool!(kind: "retrospective", name: "Rétrospectives", creator: @other).root_recording ]
    end
  end

  def retro(board: @board, **attrs)
    backstage { Retrospective.start!(board, creator: @other, **attrs) }
  end

  def read(id = @project.id, **params)
    get "/api/v1/my/projects/#{id}/retrospectives", params: params
    assert_response :success
    JSON.parse(response.body)["project_retrospectives"]
  end

  def read_retro(recording, project_id: @project.id)
    get "/api/v1/my/projects/#{project_id}/retrospectives/#{recording.id}"
    assert_response :success
    JSON.parse(response.body)["project_retrospective"]
  end

  def write(verb, path, body = {})
    send(verb, path, params: body.to_json,
                     headers: { "Content-Type" => "application/json", "Origin" => ORIGIN, "X-Hub-Id" => @hub.id.to_s })
  end

  test "the list: newest first, with kind, date, facilitator and counts, and what the new form offers" do
    older = retro(title: "Rétro de printemps", held_on: Date.new(2026, 4, 2), facilitator_id: @me.id)
    older.update_columns(created_at: 2.days.ago)
    backstage do
      older.recordable.add_note!(kind: "high", text: "La visite de terrain", creator: @other)
      older.recordable.add_action!(title: "Faire valider la palette", creator: @other, due_on: Date.current + 7)
    end
    newer = retro(kind: "follow_up")

    body = read
    assert_equal({ "id" => @project.id, "name" => "Forêt comestible d'Erpent", "hub_id" => @hub.id, "writable" => true }, body["project"])
    assert_equal @board.id, body["board"]["id"]
    rows = body["retrospectives"]
    assert_equal [ newer.id, older.id ], rows.map { _1["id"] }
    assert_equal [ "Rétro de suivi à 1 an", "Suivi" ], rows.first.values_at("title", "kind_label")
    assert_nil rows.first["held_on"]
    assert_equal [ "2026-04-02", "2 avril 2026" ], rows.last.values_at("held_on", "held_on_label")
    assert_equal @me.display_name, rows.last.dig("facilitator", "name")
    assert_equal [ 1, 1 ], rows.last.values_at("notes_count", "actions_count")
    assert_equal %w[end_of_project follow_up], body["kinds"].map { _1["value"] }
    assert_equal (Date.current + 7).iso8601, body["default_held_on"]
    assert_includes body["members"].map { _1["id"] }, @other.id
  end

  test "one retro: every field of the template, its steps, notes, votes and actions" do
    rec = retro(title: "Rétro du verger", held_on: Date.new(2026, 12, 10))
    backstage do
      rec.recordable.apply_fields!(client_rating: "4/5", project_sheet: { hours: { planned: "120 h" } },
                                   aar: { quality: { lesson: "Valider la palette plus tôt" } }, checklist: { thanks: "1" })
      @keep = rec.recordable.add_note!(kind: "keep", text: "La visite à deux", creator: @other)
    end
    write :patch, "/api/v1/recordings/#{@keep.id}", { voted: true }
    assert_response :success

    r = read_retro(rec)["retrospective"]
    assert_equal %w[prep timeline aar kiss decisions follow], r["steps"]
    assert_equal "4/5", r["client_rating"]
    assert_equal "120 h", r.dig("project_sheet", "hours", "planned")
    assert_equal Retrospective::SHEET_ROWS, r["project_sheet"].keys
    assert_equal "Forêt comestible d'Erpent", r.dig("project_sheet", "client", "planned"), "prefilled by the model"
    assert_equal "Valider la palette plus tôt", r.dig("aar", "quality", "lesson")
    assert r.dig("checklist", "thanks")
    assert_not r.dig("checklist", "archive")
    note = r["notes"].sole
    assert_equal [ "keep", "La visite à deux", 1, true, false ], note.values_at("kind", "text", "votes_count", "voted", "mine")
    assert_equal [ 2, 3, 3 ], r.values_at("votes_left", "votes_per_person", "max_actions")
    assert_empty r["actions"]
    assert_nil r["actions_list"]
  end

  test "a follow-up retro has its observations step" do
    assert_equal %w[prep observations timeline aar kiss decisions follow], read_retro(retro(kind: "follow_up"))["retrospective"]["steps"]
  end

  test "the gestures go through the existing doors with the screen's cookie" do
    write :post, "/api/v1/recordings", { type: "Retrospective", project_id: @project.id, parent_id: @board.id,
                                         title: "Rétro de fin de chantier", held_on: "2026-12-12", facilitator_id: @other.id }
    assert_response :created
    created = Recording.find(JSON.parse(response.body).dig("recording", "id"))
    assert_equal "Rétro de fin de chantier", read["retrospectives"].first["title"]

    write :patch, "/api/v1/recordings/#{created.id}", { title: "Rétro du chantier", project_sheet: { deliverables: { actual: "Plan et palette" } },
                                                        client_liked: "La présentation" }
    assert_response :success
    r = read_retro(created)["retrospective"]
    assert_equal [ "Rétro du chantier", "La présentation" ], r.values_at("title", "client_liked")
    assert_equal "Plan et palette", r.dig("project_sheet", "deliverables", "actual")
    assert_equal @other.id, r.dig("facilitator", "id")
  end

  test "sticky notes and votes through the existing doors: stuck, voted three times at most, taken off" do
    rec = retro
    ids = %w[keep improve start stop].map do |kind|
      write :post, "/api/v1/recordings", { type: "RetroNote", project_id: @project.id, parent_id: rec.id, kind: kind, title: "Piste #{kind}" }
      assert_response :created
      JSON.parse(response.body).dig("recording", "id")
    end
    r = read_retro(rec)["retrospective"]
    assert_equal %w[keep improve start stop], r["notes"].map { _1["kind"] }
    assert r["notes"].all? { _1["mine"] }

    ids.first(3).each do |id|
      write :patch, "/api/v1/recordings/#{id}", { voted: true }
      assert_response :success
    end
    write :patch, "/api/v1/recordings/#{ids.last}", { voted: true }
    assert_response :unprocessable_content, "three tokens per person"
    assert_includes response.body, "Tu as déjà posé tes 3 gommettes", "the refusal says it in French, not « Translation missing »"
    r = read_retro(rec)["retrospective"]
    assert_equal 0, r["votes_left"]
    assert_equal [ 1, 1, 1, 0 ], r["notes"].map { _1["votes_count"] }

    write :patch, "/api/v1/recordings/#{ids.first}", { voted: false }
    assert_response :success
    write :delete, "/api/v1/recordings/#{ids.second}"
    assert_response :success
    r = read_retro(rec)["retrospective"]
    assert_equal 2, r["votes_left"], "a trashed note no longer holds a token"
    assert_equal %w[keep start stop], r["notes"].map { _1["kind"] }
    assert_equal 3, read["retrospectives"].first["notes_count"]
  end

  test "a note's text is squished, never blank, and only its author rewrites it" do
    rec = retro
    write :post, "/api/v1/recordings", { type: "RetroNote", project_id: @project.id, parent_id: rec.id, kind: "high", title: "  La   visite\n à deux " }
    assert_response :created
    mine = JSON.parse(response.body).dig("recording", "id")
    assert_equal "La visite à deux", Recording.find(mine).title

    write :post, "/api/v1/recordings", { type: "RetroNote", project_id: @project.id, parent_id: rec.id, kind: "high", title: "   " }
    assert_response :unprocessable_content
    assert_equal "title_required", JSON.parse(response.body).dig("error", "code")

    write :patch, "/api/v1/recordings/#{mine}", { title: " Le  chantier " }
    assert_response :success
    assert_equal "Le chantier", Recording.find(mine).title

    theirs = backstage { rec.recordable.add_note!(kind: "keep", text: "La palette", creator: @other) }
    write :patch, "/api/v1/recordings/#{theirs.id}", { title: "Autre chose" }
    assert_response :forbidden
    assert_equal "not_editable", JSON.parse(response.body).dig("error", "code")
    assert_equal "La palette", theirs.reload.title
    write :patch, "/api/v1/recordings/#{theirs.id}", { voted: true }
    assert_response :success, "voting stays open to everyone"
  end

  test "decisions: three actions at most, each a to-do of the project, done through its own door" do
    rec = retro(title: "Rétro du verger")
    3.times do |i|
      write :post, "/api/v1/recordings", { type: "Todo", project_id: @project.id, parent_id: rec.id, title: "Tâche #{i + 1}",
                                           due_on: "2027-01-1#{i}", assignee_ids: [ @other.id ] }
      assert_response :created
    end
    write :post, "/api/v1/recordings", { type: "Todo", project_id: @project.id, parent_id: rec.id, title: "Tâche 4", due_on: "2027-01-20" }
    assert_response :unprocessable_content
    assert_equal "retro_actions_full", JSON.parse(response.body).dig("error", "code")

    r = read_retro(rec)["retrospective"]
    assert_equal [ "Tâche 1", "Tâche 2", "Tâche 3" ], r["actions"].map { _1["title"] }
    assert_equal [ @other.display_name ], r["actions"].first["assignees"]
    assert_equal "2027-01-10", r["actions"].first["due_on"]
    list = r["actions_list"]
    assert_equal Recording.find(r["actions"].first["id"]).parent_id, list["id"], "filed in the retro's own list"

    write :patch, "/api/v1/recordings/#{r["actions"].first["id"]}", { completed: true }
    assert_response :success
    assert read_retro(rec)["retrospective"]["actions"].first["completed"]
    assert_equal 3, read["retrospectives"].find { _1["id"] == rec.id }["actions_count"]
  end

  test "an action is never posed on someone who cannot see the project, here a person of another hub" do
    rec = retro
    elsewhere = User.create!(email_address: "catalunya-only@exemple.org", full_name: "Jordi Exemple", password: SecureRandom.hex(16))
    hubs(:catalunya).memberships.create!(user: elsewhere, role: "member")
    assert_no_difference -> { Recording.where(recordable_type: "Todo").count } do
      write :post, "/api/v1/recordings", { type: "Todo", project_id: @project.id, parent_id: rec.id, title: "Fuite",
                                           due_on: "2027-01-10", assignee_ids: [ @other.id, elsewhere.id ] }
    end
    assert_response :unprocessable_content
    body = JSON.parse(response.body)["error"]
    assert_equal [ "not_project_members", [ elsewhere.id ] ], [ body["code"], body["user_ids"] ]
    assert_empty read_retro(rec)["retrospective"]["actions"]
  end

  test "the cap is counted again under the retro's lock, past the door's own check" do
    rec = retro
    3.times { |i| backstage { rec.recordable.add_action!(title: "Tâche #{i}", due_on: "2027-01-10", creator: @other) } }
    assert_raises(Retrospective::ActionsFull) { backstage { rec.recordable.add_action!(title: "De trop", due_on: "2027-01-10", creator: @other) } }
    assert_equal 3, rec.recordable.reload.actions.size
  end

  test "follow: the checklist, the visit date and the observations save; « Préparer la rétro de suivi » is a new retro of the follow-up kind" do
    rec = retro(facilitator_id: @other.id)
    write :patch, "/api/v1/recordings/#{rec.id}", { checklist: { thanks: true, playbook: true }, follow_up_on: "2027-11-15" }
    assert_response :success
    r = read_retro(rec)["retrospective"]
    assert_equal [ true, true, false ], r["checklist"].values_at("thanks", "playbook", "archive")
    assert_equal "2027-11-15", r["follow_up_on"]

    write :post, "/api/v1/recordings", { type: "Retrospective", kind: "follow_up", project_id: @project.id, parent_id: @board.id,
                                         held_on: "2027-11-15", facilitator_id: @other.id }
    assert_response :created
    suivi = Recording.find(JSON.parse(response.body).dig("recording", "id"))
    s = read_retro(suivi)["retrospective"]
    assert_equal [ "follow_up", "2027-11-15", @other.id ], [ s["kind"], s["held_on"], s.dig("facilitator", "id") ]
    assert_equal I18n.t("retrospectives.default_title.follow_up"), s["title"]
    assert_includes s["steps"], "observations"

    write :patch, "/api/v1/recordings/#{suivi.id}", { follow_up_observations: { survival: "Huit plants sur dix ont repris" } }
    assert_response :success
    assert_equal "Huit plants sur dix ont repris", read_retro(suivi)["retrospective"].dig("follow_up_observations", "survival")
  end

  test "the thread under the retro: comments, boosts and who is notified, through the spine's doors" do
    rec = retro
    write :post, "/api/v1/recordings/#{rec.id}/comments", { body: "<p>Merci pour la séance</p>" }
    assert_response :success
    write :post, "/api/v1/recordings/#{rec.id}/boost", { content: "🙌" }
    assert_response :success

    r = read_retro(rec)["retrospective"]
    assert_equal 1, r["comments"].size
    assert_includes r["comments"].first["body_html"], "Merci pour la séance"
    assert_equal [ [ "🙌", true ] ], r["boosts"].map { _1.values_at("content", "mine") }
    assert r["can_comment"]
    assert r["can_boost"]
    assert_not r["comments_closed"]
    assert r.dig("subscription", "can_subscribe")
  end

  test "a reader cannot stick, vote or take off a note" do
    closed, board = project("Pépinière", access: "invite_only")
    rec = retro(board: board)
    keep = backstage { rec.recordable.add_note!(kind: "keep", text: "La visite", creator: @other) }
    write :post, "/api/v1/recordings", { type: "RetroNote", project_id: closed.id, parent_id: rec.id, kind: "keep", title: "Intrus" }
    assert_response :forbidden
    write :patch, "/api/v1/recordings/#{keep.id}", { voted: true }
    assert_response :forbidden
    write :delete, "/api/v1/recordings/#{keep.id}"
    assert_response :forbidden
    assert_equal [ [ "La visite", 0 ] ], read_retro(rec, project_id: closed.id)["retrospective"]["notes"].map { _1.values_at("text", "votes_count") }
  end

  test "an invite-only project I am not a member of: read only, no people, every write refused" do
    closed, board = project("Pépinière", access: "invite_only")
    rec = retro(board: board)
    body = read(closed.id)
    assert_not body["project"]["writable"]
    assert_empty body["members"]
    assert_empty read_retro(rec, project_id: closed.id)["members"]

    write :patch, "/api/v1/recordings/#{rec.id}", { client_rating: "1/5" }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    write :post, "/api/v1/recordings", { type: "Retrospective", project_id: closed.id, parent_id: board.id }
    assert_response :forbidden
    write :post, "/api/v1/recordings", { type: "Todo", project_id: closed.id, parent_id: rec.id, title: "Intrus", due_on: "2027-01-10" }
    assert_response :forbidden
    r = read_retro(rec, project_id: closed.id)["retrospective"]
    assert_equal [ false, false, false, [] ], [ r["can_comment"], r["can_boost"], r.dig("subscription", "can_subscribe"), r.dig("subscription", "candidates") ]
  end

  test "Nova is never offered as a facilitator or an action carrier" do
    nova = User.create!(email_address: "nova-retro@exemple.org", full_name: "Nova", kind: "ai", password: SecureRandom.hex(16))
    @hub.memberships.create!(user: nova, role: "member")
    backstage { @project.project_memberships.create!(user: nova) }
    assert_not_includes read["members"].map { _1["id"] }, nova.id
    assert_not_includes read_retro(retro)["retrospective"].dig("subscription", "candidates").map { _1["id"] }, nova.id
  end

  test "a second board is picked by board_id; an unknown one, a retro elsewhere or trashed: 404" do
    second = backstage { @project.install_tool!(kind: "retrospective", name: "Rétros de suivi", creator: @other).root_recording }
    here = retro(board: second, title: "Ici")
    assert_equal [ "Ici" ], read(board_id: second.id)["retrospectives"].map { _1["title"] }
    assert_equal [ @board.id, second.id ], read["boards"].map { _1["id"] }

    get "/api/v1/my/projects/#{@project.id}/retrospectives", params: { board_id: 0 }
    assert_response :not_found
    get "/api/v1/my/projects/#{@project.id}/retrospectives/#{here.id}"
    assert_response :not_found, "the retro lives on the other board"

    trashed = retro
    backstage { trashed.trash! }
    get "/api/v1/my/projects/#{@project.id}/retrospectives/#{trashed.id}"
    assert_response :not_found
  end

  test "another hub, a project without the tool, an Academy session I cannot open: 404" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other, role: "admin")
    far, = project("Ailleurs", hub: elsewhere, member: true, access: "all_access")
    get "/api/v1/my/projects/#{far.id}/retrospectives"
    assert_response :not_found

    bare = backstage do
      Project.create!(hub: @hub, name: "Sans rétro", kind: "circle", creator: @other).tap { _1.project_memberships.create!(user: @me) }
    end
    get "/api/v1/my/projects/#{bare.id}/retrospectives"
    assert_response :not_found

    session, = project("Session fermée", kind: "academy", access: "invite_only")
    get "/api/v1/my/projects/#{session.id}/retrospectives"
    assert_response :not_found
  end

  test "a token without the projecto scope is refused" do
    delete session_path
    token = ApiToken.create!(user: @me, hub: @hub, name: "Planto seul", scopes: %w[planto])
    get "/api/v1/my/projects/#{@project.id}/retrospectives", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end
end
