require "test_helper"

# v2, the page of one to-do (GET /api/v1/my/projects/:project_id/todos/:id) and
# where it can go (…/destinations). One test per line of the v1 page inventory
# (`todos/show`): title, completion state and who added it, assignees, « Quand
# c'est fait », due date, recurrence (series and occurrence), notes (rendered and
# sanitized), subtasks, comments, boosts, subscribers; then the gestures the
# React page takes from the existing doors (PATCH /todos/:id, subtasks,
# comments, move, copy, trash). Access: member, read-only reader, 404 outside
# the project's visible To-dos tool, closed Academy session, other hub, 401.
class ApiMyProjectTodoTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com".freeze

  setup do
    @me = users(:one)
    @other = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # a hub admin writes everywhere
    @project, @todoset = project("Verger", member: true)
    @list = list("Printemps")
    sign_in_as @me
  end

  def backstage(&) = Current.set(session: nil, user: @other, &)

  def project(name, member: false, hub: @hub, **attrs)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other, access: "invite_only", **attrs)
      p.project_memberships.create!(user: @me) if member
      p.project_memberships.create!(user: @other)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @other).root_recording ]
    end
  end

  def list(title, todoset: @todoset, project: @project)
    backstage { Recording.compose!(bucket: project, creator: @other, parent: todoset, recordable: Todolist.new, title: title) }
  end

  def todo(container, title, project: @project, **attrs)
    backstage { Recording.compose!(bucket: project, creator: @other, parent: container, recordable: Todo.new(**attrs), title: title) }
  end

  def read(t, project: @project)
    get "/api/v1/my/projects/#{project.id}/todos/#{t.id}"
    assert_response :success
    JSON.parse(response.body)["project_todo"]
  end

  def write(verb, path, body = {}, hub: @hub)
    send(verb, path, params: body.to_json,
                     headers: { "Content-Type" => "application/json", "Origin" => ORIGIN, "X-Hub-Id" => hub.id.to_s })
  end

  test "a member reads the page: header, assignees, watchers, due date, notes sanitized, subtasks, comments, boosts" do
    group = backstage { Recording.compose!(bucket: @project, creator: @other, parent: @list, recordable: TodoGroup.new, title: "Semis") }
    t = todo(group, "Tailler les pommiers", due_on: Date.new(2026, 12, 20))
    backstage do
      t.recordable.update!(notes: %(<p>Voir <a href="https://exemple.org/taille">le guide</a></p><script>alert(1)</script>))
      t.recordable.assignee_ids = [ @me.id ]
      t.recordable.completion_watcher_ids = [ @other.id ]
      Recording.compose!(bucket: @project, creator: @other, parent: t, recordable: Comment.new(body: "<p>Je prends <strong>le sécateur</strong></p><img src=x onerror=alert(2)>"))
      t.boost!(booster: @other, content: "🌳")
      t.subscribe!(@other)
    end
    sub = todo(t, "Affûter le sécateur")
    backstage { sub.recordable.complete!(by: @other) }

    page = read(t)
    assert page.dig("project", "writable")
    assert_equal({ "id" => @list.id, "title" => "Printemps" }, page["list"])
    assert_equal({ "id" => group.id, "title" => "Semis" }, page["group"])
    assert_nil page["parent_todo"]
    assert_equal @todoset.id, page.dig("todoset", "id")

    todo = page["todo"]
    assert_equal "Tailler les pommiers", todo["title"]
    assert_not todo["completed"]
    assert_equal @other.display_name, todo.dig("creator", "name")
    assert_equal "2026-12-20", todo["due_on"]
    assert_equal [ @me.id ], todo["assignees"].map { _1["id"] }
    assert_equal [ @other.id ], todo["completion_watchers"].map { _1["id"] }
    assert_includes todo["notes_html"], %(<a href="https://exemple.org/taille">le guide</a>)
    assert_not_includes todo["notes_html"], "<script"
    assert todo["notes_editable"]
    assert_nil todo["recurrence"]

    assert_equal [ [ "Affûter le sécateur", true ] ], page["subtasks"].map { [ _1["title"], _1["completed"] ] }
    assert_equal 1, page["comments"].size
    assert_includes page["comments"].first["body_html"], "<strong>le sécateur</strong>"
    assert_not_includes page["comments"].first["body_html"], "onerror"
    assert_equal [ "🌳" ], page["boosts"].map { _1["content"] }
    assert_equal [ false ], page["boosts"].map { _1["mine"] }
    assert_equal false, page["comments_closed"]
    assert_includes page["subscribers"].map { _1["id"] }, @other.id
    assert_not page["subscribed"]
    assert_equal [ @me.id, @other.id ].sort, page["people"].map { _1["id"] }.sort
  end

  test "a subtask has its own page, which names its parent to-do" do
    t = todo(@list, "Tailler")
    sub = todo(t, "Affûter")
    page = read(sub)
    assert_equal({ "id" => t.id, "title" => "Tailler" }, page["parent_todo"])
    assert_equal @list.id, page.dig("list", "id")
  end

  test "a loose to-do has no list" do
    loose = backstage { @todoset.loose_todolist!(creator: @other) }
    assert_nil read(todo(loose, "Arroser"))["list"]
  end

  test "recurrence: a series lists its occurrences, an occurrence points to its series" do
    series = backstage do
      TodoComposer.add!(@list, creator: @other, attrs: { title: "Arroser", due_on: Date.current + 1, recurrence: "weekly" })
    end
    page = read(series)
    assert_equal "series", page.dig("todo", "recurrence", "role")
    assert page.dig("todo", "recurrence", "label").present?
    instance_id = page.dig("todo", "recurrence", "instances").first["id"]

    occ = read(Recording.find(instance_id))
    assert_equal "instance", occ.dig("todo", "recurrence", "role")
    assert_equal series.id, occ.dig("todo", "recurrence", "series", "id")
  end

  test "notes with an attachment are editable in the app: source described, attachment kept on save; a raw video is kept intact" do
    t = todo(@list, "Plan")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    backstage { t.recordable.update!(notes: %(<p>Le plan</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)) }
    todo = read(t)["todo"]
    assert todo["notes_editable"]
    assert_includes todo["notes_html"], "<img"
    assert_includes todo["notes_source_html"], %(filename="plan.png")

    write(:patch, "/api/v1/todos/#{t.id}", { notes: todo["notes_source_html"].sub("Le plan", "Le plan révisé") })
    assert_response :success
    assert_equal 1, t.recordable.reload.notes.body.attachments.size, "the attached file is kept"
    assert_includes t.recordable.notes.to_s, "Le plan révisé"

    write(:patch, "/api/v1/todos/#{t.id}", { notes: %(<p>Sans.</p><action-text-attachment sgid="#{blob.attachable_sgid}x"></action-text-attachment>) })
    assert_response :success
    assert_equal 0, t.recordable.reload.notes.body.attachments.size, "a sgid the notes never carried attaches nothing"

    v = todo(@list, "Vidéo")
    backstage { v.recordable.update!(notes: "<p>Avant</p>") }
    ActionText::RichText.where(record: v.recordable, name: "notes").update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    page = read(v)["todo"]
    assert page["notes_editable"], "a raw video is kept intact by the editor"
    assert_includes page["notes_source_html"], "<bloc-garde"
    assert_not_includes page["notes_source_html"], "<video"
    write(:patch, "/api/v1/todos/#{v.id}", { notes: page["notes_source_html"].sub("Avant", "Après") })
    assert_response :success
    assert_includes v.recordable.reload.notes.body.to_html, "Après"
    assert_includes v.recordable.notes.body.to_html, %(<video src="https://exemple.org/v.mp4"></video>)
    write(:patch, "/api/v1/todos/#{v.id}", { notes: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>) })
    assert_response :success
    assert_no_match(/<iframe|<video/, v.recordable.reload.notes.body.to_html, "a raw block from the client is never written")
    write(:patch, "/api/v1/todos/#{v.id}", { title: "Vidéo bis" })
    assert_response :success
  end

  test "« Tâche prioritaire » : offerte à qui écrit sur une tâche ni cochée ni série, avec l'état de la personne" do
    t = todo(@list, "Arroser")
    assert_equal({ "on" => false }, read(t).dig("todo", "up_next"))
    write(:post, "/api/v1/recordings/#{t.id}/up_next")
    assert_response :created
    assert_equal({ "on" => true }, read(t).dig("todo", "up_next"))
    write(:delete, "/api/v1/recordings/#{t.id}/up_next")
    assert_equal({ "on" => false }, read(t).dig("todo", "up_next"))

    backstage { UpNextItem.toggle!(user: @other, recording: t) }
    assert_equal({ "on" => false }, read(t).dig("todo", "up_next"), "la liste est celle de la personne")

    backstage { t.recordable.complete!(by: @other) }
    assert_nil read(t).dig("todo", "up_next"), "une tâche cochée quitte les prioritaires"

    series = backstage { TodoComposer.add!(@list, creator: @other, attrs: { title: "Tailler", due_on: Date.current + 1, recurrence: "weekly", recurrence_until: Date.current + 60 }) }
    assert_nil read(series).dig("todo", "up_next")

    closed, set = project("Fermé")
    c = todo(set, "Lecture", project: closed)
    assert_nil read(c, project: closed).dig("todo", "up_next"), "un lecteur n'a pas le menu de la ligne"
  end

  test "« Ranger sous une tâche » : les voisines qui peuvent accueillir, rien pour une série, une occurrence, une porteuse de sous-tâches ou un lecteur" do
    a = todo(@list, "Tailler")
    b = todo(@list, "Pailler")
    assert_equal [ b.id ], read(a).dig("todo", "nest_hosts").map { _1["id"] }
    assert_equal [ "Tailler" ], read(b).dig("todo", "nest_hosts").map { _1["title"] }

    write(:post, "/api/v1/todos/#{a.id}/nest", { host_id: b.id })
    assert_response :success
    assert_equal [], read(a).dig("todo", "nest_hosts"), "une sous-tâche ne se range pas plus bas"
    assert_equal [], read(b).dig("todo", "nest_hosts"), "une porteuse de sous-tâches ne s'imbrique pas"

    series = backstage { TodoComposer.add!(@list, creator: @other, attrs: { title: "Arroser", due_on: Date.current + 1, recurrence: "weekly", recurrence_until: Date.current + 60 }) }
    assert_equal [], read(series).dig("todo", "nest_hosts")
    instance = Recording.find(read(series).dig("todo", "recurrence", "instances").first["id"])
    assert_equal [], read(instance).dig("todo", "nest_hosts")

    closed, set = project("Fermé")
    l = list("Là", todoset: set, project: closed)
    c = todo(l, "Un", project: closed)
    todo(l, "Deux", project: closed)
    assert_equal [], read(c, project: closed).dig("todo", "nest_hosts")
  end

  test "the « Répéter » field: palette and rule for a writer on a dated to-do; none on an occurrence, without a due date, or for a reader" do
    t = todo(@list, "Arroser", due_on: Date.current + 2)
    repeat = read(t).dig("todo", "repeat")
    assert_equal "none", repeat["rule"]
    assert_nil repeat["until"]
    assert_equal Todo::RECURRENCES, repeat["options"].map { _1["value"] }
    assert_equal "Ne pas répéter", repeat["options"].first["label"]

    series = backstage { TodoComposer.add!(@list, creator: @other, attrs: { title: "Tailler", due_on: Date.current + 1, recurrence: "weekly", recurrence_until: Date.current + 60 }) }
    repeat = read(series).dig("todo", "repeat")
    assert_equal "weekly", repeat["rule"]
    assert_equal (Date.current + 60).iso8601, repeat["until"]
    instance = Recording.find(read(series).dig("todo", "recurrence", "instances").first["id"])
    assert_nil read(instance).dig("todo", "repeat"), "the schedule belongs to the series"

    assert_nil read(todo(@list, "Sans date")).dig("todo", "repeat"), "a rule needs an anchor"

    closed, set = project("Fermé")
    lecture = todo(list("Liste", todoset: set, project: closed), "Lire", project: closed, due_on: Date.current + 3)
    assert_nil read(lecture, project: closed).dig("todo", "repeat")
  end

  test "changing the rule through PATCH /todos/:id: set, change with an end date, stop; a reader and a forged rule change nothing" do
    t = todo(@list, "Arroser", due_on: Date.current + 2)
    write(:patch, "/api/v1/todos/#{t.id}", { recurrence: "weekly", recurrence_until: (Date.current + 90).iso8601 })
    assert_response :success
    page = read(t).dig("todo")
    assert_equal "series", page.dig("recurrence", "role")
    assert_equal "weekly", page.dig("repeat", "rule")
    assert_equal (Date.current + 90).iso8601, page.dig("repeat", "until")

    write(:patch, "/api/v1/todos/#{t.id}", { recurrence: "daily", recurrence_until: "" })
    page = read(t).dig("todo")
    assert_equal "daily", page.dig("repeat", "rule")
    assert_nil page.dig("repeat", "until")

    write(:patch, "/api/v1/todos/#{t.id}", { recurrence: "none", recurrence_until: "" })
    page = read(t).dig("todo")
    assert_nil page["recurrence"], "the series is stopped"
    assert_equal "none", page.dig("repeat", "rule")

    write(:patch, "/api/v1/todos/#{t.id}", { recurrence: "toutes-les-lunes" })
    assert_equal "none", read(t).dig("todo", "repeat", "rule"), "a rule outside the palette poses nothing"

    closed, set = project("Fermé")
    lecture = todo(list("Liste", todoset: set, project: closed), "Lire", project: closed, due_on: Date.current + 3)
    write(:patch, "/api/v1/todos/#{lecture.id}", { recurrence: "weekly" })
    assert_response :forbidden
    assert_equal "none", lecture.recordable.reload.recurrence
  end

  test "the project resolves in its own hub, without X-Hub-Id" do
    p, set = project("Huerta", member: true, hub: hubs(:catalunya))
    t = todo(list("Plantar", todoset: set, project: p), "Regar", project: p)
    page = read(t, project: p)
    assert_equal hubs(:catalunya).id, page.dig("project", "hub_id")
  end

  test "404: another project's to-do, trashed, under a trashed list, a card subtask, not a to-do" do
    other_project, other_set = project("Ailleurs", member: true)
    elsewhere = todo(list("Là-bas", todoset: other_set, project: other_project), "Pas ici", project: other_project)
    get "/api/v1/my/projects/#{@project.id}/todos/#{elsewhere.id}"
    assert_response :not_found

    trashed = todo(@list, "Jetée")
    trashed.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{@project.id}/todos/#{trashed.id}"
    assert_response :not_found

    gone = list("Partie")
    under = todo(gone, "Dessous")
    gone.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{@project.id}/todos/#{under.id}"
    assert_response :not_found

    get "/api/v1/my/projects/#{@project.id}/todos/#{@list.id}"
    assert_response :not_found

    card = backstage { Recording.compose!(bucket: @project, creator: @other, recordable: Card.new, title: "Carte") }
    card_subtask = todo(card, "Sous-tâche de carte")
    get "/api/v1/my/projects/#{@project.id}/todos/#{card_subtask.id}"
    assert_response :not_found

    tool_off = todo(@list, "Outil éteint")
    @project.tools.find_by(kind: "todoset").update!(enabled: false)
    get "/api/v1/my/projects/#{@project.id}/todos/#{tool_off.id}"
    assert_response :not_found
  end

  # L'écran Academy › Tâches (React) ouvre les tâches et les listes d'une session par ces pages : une session où je suis
  # membre se lit et s'écrit comme un projet ordinaire (renommer, cocher, déplacer dans une autre liste).
  test "an Academy session I belong to opens its to-dos and writes them like any project" do
    academy, set = project("Taille d'hiver", kind: "academy", member: true)
    logistique = list("Logistique", todoset: set, project: academy)
    avant = list("Avant", todoset: set, project: academy)
    t = todo(logistique, "Réserver la salle", project: academy)
    page = read(t, project: academy)
    assert_equal "Réserver la salle", page.dig("todo", "title")

    write(:patch, "/api/v1/todos/#{t.id}", { title: "Réserver la grande salle", completed: true })
    assert_response :success
    assert_equal "Réserver la grande salle", read(t, project: academy).dig("todo", "title")
    write(:patch, "/api/v1/recordings/#{t.id}/move", { destination_parent_id: avant.id })
    assert_response :success
    assert_equal avant.id, t.reload.parent_id, "glisser une tâche dans une autre liste de la session (v1 : todo-drag)"
    write(:patch, "/api/v1/todolists/#{avant.id}", { title: "Avant la session" })
    assert_response :success
    assert_equal "Avant la session", avant.reload.title.squish
  end

  test "closed Academy session and a hub I am not in: 404; no session: 401" do
    academy, set = project("Session fermée", kind: "academy")
    t = todo(list("Logistique", todoset: set, project: academy), "Réserver la salle", project: academy)
    get "/api/v1/my/projects/#{academy.id}/todos/#{t.id}"
    assert_response :not_found
    assert_not_includes response.body, "Réserver"

    secret, set2 = project("Secret", hub: hubs(:catalunya))
    s = todo(list("Privé", todoset: set2, project: secret), "Confidentiel", project: secret)
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{secret.id}/todos/#{s.id}"
    assert_response :not_found
    assert_not_includes response.body, "Confidentiel"

    reset!
    get "/api/v1/my/projects/#{@project.id}/todos/#{todo(@list, "X").id}"
    assert_response :unauthorized
  end

  test "a reader of an invite-only project reads, gets no people, and every write is refused" do
    closed, set = project("Standard fermé")
    t = todo(list("Liste", todoset: set, project: closed), "Lire seulement", project: closed)
    page = read(t, project: closed)
    assert_not page.dig("project", "writable")
    assert_equal [], page["people"]

    [
      [ :patch, "/api/v1/todos/#{t.id}", { title: "Intrus" } ],
      [ :post, "/api/v1/recordings/#{t.id}/subtasks", { title: "Intrus" } ],
      [ :post, "/api/v1/recordings/#{t.id}/comments", { body: "<p>Intrus</p>" } ],
      [ :delete, "/api/v1/recordings/#{t.id}", {} ]
    ].each do |verb, path, body|
      write(verb, path, body)
      assert_response :forbidden, "#{verb} #{path}"
      assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal "Lire seulement", t.reload.title
  end

  test "editing through PATCH /todos/:id: title, notes, due date, assignees, watchers, complete and reopen" do
    t = todo(@list, "Tailler")
    write(:patch, "/api/v1/todos/#{t.id}", { title: "Tailler les poiriers", notes: "<p>Avant la sève</p>", due_on: "2026-12-24",
                                             assignee_ids: [ @other.id ], completion_watcher_ids: [ @me.id ] })
    assert_response :success
    page = read(t)
    assert_equal "Tailler les poiriers", page.dig("todo", "title")
    assert_includes page.dig("todo", "notes_html"), "Avant la sève"
    assert_equal "2026-12-24", page.dig("todo", "due_on")
    assert_equal [ @other.id ], page.dig("todo", "assignees").map { _1["id"] }
    assert_equal [ @me.id ], page.dig("todo", "completion_watchers").map { _1["id"] }

    write(:patch, "/api/v1/todos/#{t.id}", { due_on: "", assignee_ids: [] })
    page = read(t)
    assert_nil page.dig("todo", "due_on")
    assert_equal [], page.dig("todo", "assignees")

    write(:patch, "/api/v1/todos/#{t.id}", { completed: true })
    page = read(t)
    assert page.dig("todo", "completed")
    assert_equal @me.display_name, page.dig("todo", "completer", "name")
    write(:patch, "/api/v1/todos/#{t.id}", { completed: false })
    assert_not read(t).dig("todo", "completed")
  end

  test "subtasks: add, check, trash" do
    t = todo(@list, "Tailler")
    write(:post, "/api/v1/recordings/#{t.id}/subtasks", { title: "Affûter" })
    assert_response :created
    sid = read(t)["subtasks"].first["id"]
    write(:patch, "/api/v1/todos/#{sid}", { completed: true })
    assert_response :success
    assert read(t)["subtasks"].first["completed"]
    write(:delete, "/api/v1/recordings/#{t.id}/subtasks/#{sid}")
    assert_response :no_content
    assert_equal [], read(t)["subtasks"]
  end

  test "comment, follow and trash through the spine" do
    t = todo(@list, "Tailler")
    write(:post, "/api/v1/recordings/#{t.id}/comments", { body: "<p>C'est fait pour le rang 1</p>" })
    assert_response :created
    write(:post, "/api/v1/recordings/#{t.id}/subscription")
    page = read(t)
    assert_includes page["comments"].last["body_html"], "rang 1"
    assert page["subscribed"]
    # What the comment's ••• menu reads (`CommentMenuFields`, shared with meetings).
    mien = page["comments"].last
    assert mien["can_edit"]
    assert mien["can_trash"]
    assert mien["can_boost"]
    assert_not mien["bookmarked"]
    assert_equal [], mien["boosts"]
    assert_kind_of Array, mien["notified"]
    assert_match(/\.\d{3}/, mien["created_at"])

    write(:delete, "/api/v1/recordings/#{t.id}")
    assert_response :no_content
    get "/api/v1/my/projects/#{@project.id}/todos/#{t.id}"
    assert_response :not_found
  end

  test "destinations: move leaves the current list out, copy offers it; loose list, read-only, archived, templates and other hubs never" do
    autumn = list("Automne")
    group = backstage { Recording.compose!(bucket: @project, creator: @other, parent: autumn, recordable: TodoGroup.new, title: "Bulbes") }
    backstage { @todoset.loose_todolist!(creator: @other) }
    _closed, closed_set = project("Fermé")
    list("Pas à moi", todoset: closed_set, project: _closed)
    cat, cat_set = project("Huerta", member: true, hub: hubs(:catalunya))
    list("Otro hub", todoset: cat_set, project: cat)
    archived, archived_set = project("Rangé", member: true)
    list("Archivée", todoset: archived_set, project: archived)
    archived.update_columns(status: "archived")
    template, template_set = project("Modèle", member: true)
    list("Gabarit", todoset: template_set, project: template)
    template.update_columns(is_template: true)
    t = todo(@list, "Tailler")

    get "/api/v1/my/projects/#{@project.id}/todos/#{t.id}/destinations"
    assert_response :success
    d = JSON.parse(response.body)["destinations"]
    labels = ->(groups) { groups.flat_map { |g| g["entries"].map { "#{g.dig("project", "name")}: #{_1["label"]}" } } }
    assert_equal [ "Verger: Automne", "Verger: Automne › Bulbes" ], labels.call(d["move"])
    assert_equal [ "Verger: Printemps", "Verger: Automne", "Verger: Automne › Bulbes" ], labels.call(d["copy"])

    write(:patch, "/api/v1/recordings/#{t.id}/move", { destination_parent_id: group.id })
    assert_response :success
    assert_equal({ "id" => group.id, "title" => "Bulbes" }, read(t)["group"])

    write(:post, "/api/v1/recordings/#{t.id}/copy", { destination_parent_id: @list.id })
    assert_response :created
    assert_equal 1, Recording.where(parent: @list, recordable_type: "Todo").where(title: "Tailler").count
  end
end
