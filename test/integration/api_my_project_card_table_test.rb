require "test_helper"

# v2, le tableau de cartes d'un projet : GET /api/v1/my/projects/:id/card_tables/:id,
# la page d'une colonne (…/card_columns/:id), celle d'une carte (…/cards/:id),
# et le repli personnel d'une colonne. Les gestes passent par les portes
# existantes (colonnes, cartes, déplacer, sous-tâches, spine), vérifiées ici
# pour ce que l'écran en attend. Accès : membre, lecteur en lecture seule, 404
# hors de l'outil du projet, session Academy fermée, autre hub, 401.
class ApiMyProjectCardTableTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com".freeze

  setup do
    @me = users(:one)
    @other = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @project, @table = project("Verger", member: true)
    sign_in_as @me
  end

  def backstage(&) = Current.set(session: nil, user: @other, &)

  def project(name, member: false, hub: @hub, **attrs)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other, access: "invite_only", **attrs)
      p.project_memberships.create!(user: @me) if member
      p.project_memberships.create!(user: @other)
      [ p, p.install_tool!(kind: "card_table", name: "Tableau", creator: @other).root_recording ]
    end
  end

  def columns(table = @table) = table.children.where(recordable_type: "CardColumn").order(:position, :created_at)
  def triage(table = @table) = columns(table).find { _1.recordable.triage? }
  def done(table = @table) = columns(table).find { _1.recordable.done? }
  def work(table = @table) = columns(table).find { _1.recordable.normal? }

  def card(column, title, project: @project, **attrs)
    backstage { Card.post!(column, creator: @other, title: title, **attrs) }
  end

  def read(table = @table, project: @project)
    get "/api/v1/my/projects/#{project.id}/card_tables/#{table.id}"
    assert_response :success
    JSON.parse(response.body)["project_card_table"]
  end

  def write(verb, path, body = {}, hub: @hub)
    send(verb, path, params: body.to_json,
                     headers: { "Content-Type" => "application/json", "Origin" => ORIGIN, "X-Hub-Id" => hub.id.to_s })
  end

  test "the board: columns in order, kinds and locks, cards with due date, subtasks and assignees" do
    en_cours = work
    c = card(en_cours, "Tailler les pommiers", due_on: Date.new(2026, 12, 20), assignee_ids: [ @me.id ],
                                                subtasks: [ { title: "Affûter" }, { title: "Ramasser" } ])
    backstage { c.children.first.recordable.complete!(by: @other) }
    card(triage, "Idée en vrac")

    page = read
    assert page.dig("projet", "writable")
    assert_equal @table.id, page.dig("tableau", "id")
    assert_equal %w[triage normal not_now done], page["colonnes"].map { _1["kind"] }
    assert_equal [ true, true, false, false ], page["colonnes"].map { _1["renamable"] }
    assert_equal [ false, true, false, false ], page["colonnes"].map { _1["removable"] }
    assert_equal CardColumn::COLORS, page["couleurs"]

    col = page["colonnes"].find { _1["id"] == en_cours.id }
    ligne = col["cartes"].first
    assert_equal "Tailler les pommiers", ligne["title"]
    assert_equal "2026-12-20", ligne["due_on"]
    assert_equal({ "total" => 2, "done" => 1 }, ligne["sous_taches"])
    assert_equal [ @me.id ], ligne["assignees"].map { _1["id"] }
    assert_equal [ "Idée en vrac" ], page["colonnes"].first["cartes"].map { _1["title"] }
    assert_includes page["personnes"].map { _1["id"] }, @me.id
  end

  test "an archived column leaves the board and is counted; a trashed card is not listed" do
    extra = backstage { CardColumn.add_to!(@table, creator: @other, title: "Hiver") }
    gone = card(extra, "Partie")
    gone.update_columns(status: "trashed")
    backstage { extra.archive_with_children! }

    page = read
    assert_not_includes page["colonnes"].map { _1["title"] }, "Hiver"
    assert_equal 1, page["archivees"]
  end

  test "archived columns are listed with their cards, and reopening one brings the cards back with it" do
    extra = backstage { CardColumn.add_to!(@table, creator: @other, title: "Hiver") }
    card(extra, "Tailler")
    card(extra, "Pailler")
    backstage { extra.archive_with_children! }

    page = read
    assert_equal 1, page["archivees"]
    archivee = page["colonnes_archivees"].sole
    assert_equal [ extra.id, "Hiver", 2 ], archivee.values_at("id", "name", "cartes")
    assert archivee["archived_at"].present?
    assert_not_includes page["colonnes"].map { _1["id"] }, extra.id

    write(:post, "/api/v1/recordings/#{extra.id}/restore")
    assert_response :success
    page = read
    assert_equal 0, page["archivees"]
    assert_empty page["colonnes_archivees"]
    reouverte = page["colonnes"].find { _1["id"] == extra.id }
    assert_equal %w[Tailler Pailler].sort, reouverte["cartes"].map { _1["title"] }.sort
  end

  test "archived columns of another table or project are never listed" do
    autre_projet, autre_table = project("Potager", member: true)
    extra = backstage { CardColumn.add_to!(autre_table, creator: @other, title: "Secrète") }
    backstage { extra.archive_with_children! }

    assert_empty read["colonnes_archivees"]
    assert_equal 1, read(autre_table, project: autre_projet)["colonnes_archivees"].size
  end

  test "on hold cards carry their state, and the collapse is mine alone" do
    en_cours = work
    backstage { en_cours.recordable.update!(on_hold_enabled: true) }
    c = card(en_cours, "Attendre la pluie")
    backstage { c.recordable.move_to!(en_cours, actor: @other, on_hold: true) }

    col = read["colonnes"].find { _1["id"] == en_cours.id }
    assert col["on_hold_enabled"]
    assert col["cartes"].first["on_hold"]
    assert_not col["collapsed"]

    write :post, "/api/v1/my/projects/#{@project.id}/card_columns/#{en_cours.id}/collapse"
    assert_response :success
    assert JSON.parse(response.body)["collapsed"]
    assert read["colonnes"].find { _1["id"] == en_cours.id }["collapsed"]
    write :post, "/api/v1/my/projects/#{@project.id}/card_columns/#{en_cours.id}/collapse"
    assert_not JSON.parse(response.body)["collapsed"]

    # Triage ne se replie pas.
    write :post, "/api/v1/my/projects/#{@project.id}/card_columns/#{triage.id}/collapse"
    assert_response :forbidden
    assert_equal "column_locked", JSON.parse(response.body).dig("error", "code")
  end

  test "the column page lists cards with their author and the thread" do
    c = card(triage, "Une idée")
    backstage { c.recordable.move_to!(done, actor: @other) }
    d = done
    backstage { Recording.compose!(bucket: @project, creator: @other, parent: d, recordable: Comment.new(body: "<p>Bravo</p>")) }

    get "/api/v1/my/projects/#{@project.id}/card_columns/#{d.id}"
    assert_response :success
    page = JSON.parse(response.body)["project_card_column"]
    assert_equal "done", page.dig("colonne", "kind")
    assert_equal [ "Une idée" ], page.dig("colonne", "cartes").map { _1["title"] }
    assert_equal @other.display_name, page.dig("colonne", "cartes").first.dig("auteur", "name")
    assert page.dig("colonne", "cartes").first["completed_at"]
    assert page.dig("colonne", "cartes").first["termine_le"]
    assert_includes page["commentaires"].first["body_html"], "Bravo"
    assert_equal @table.id, page.dig("tableau", "id")
  end

  test "the column page gives termine_le even when completed_at is null" do
    c = card(triage, "Sans date")
    backstage { c.recordable.move_to!(done, actor: @other) }
    backstage { c.recordable.update_columns(completed_at: nil) }

    get "/api/v1/my/projects/#{@project.id}/card_columns/#{done.id}"
    assert_response :success
    carte = JSON.parse(response.body).dig("project_card_column", "colonne", "cartes").first
    assert_nil carte["completed_at"]
    assert carte["termine_le"].present?
  end

  test "the card page: fields, notes rendered and sanitized, destinations, subtasks, dated moves, thread" do
    backstage { work.recordable.update!(on_hold_enabled: true) }
    c = card(triage, "Greffer", due_on: Date.new(2026, 11, 2), assignee_ids: [ @me.id ],
                                content: %(<p>Voir <strong>le guide</strong></p><script>alert(1)</script>),
                                subtasks: [ { title: "Choisir le porte-greffe" } ])
    backstage { c.recordable.move_to!(work, actor: @other) }
    backstage { Recording.compose!(bucket: @project, creator: @other, parent: c, recordable: Comment.new(body: "<p>Ok</p>")) }

    get "/api/v1/my/projects/#{@project.id}/cards/#{c.id}"
    assert_response :success
    page = JSON.parse(response.body)["project_card"]
    carte = page["carte"]
    assert_equal "Greffer", carte["title"]
    assert_equal "2026-11-02", carte["due_on"]
    assert_equal [ @me.id ], carte["assignees"].map { _1["id"] }
    assert_includes carte["content_html"], "<strong>le guide</strong>"
    assert_not_includes carte["content_html"], "<script"
    assert carte["content_editable"]
    assert_equal work.id, page.dig("colonne", "id")
    assert_equal work.id.to_s, page["position"]
    values = page["destinations"].map { _1["value"] }
    assert_includes values, done.id.to_s
    assert_includes values, "#{work.id}:hold"
    assert_not_includes values, "#{triage.id}:hold"
    assert_equal [ "Choisir le porte-greffe" ], page["sous_taches"].map { _1["title"] }
    assert page["evenements"].any? { _1["action"] == "moved" && _1["colonne"].present? }
    assert_equal 1, page["commentaires"].size
  end

  test "404: another project's table, column or card, a trashed card, a subtask, the tool switched off" do
    other, other_table = project("Ailleurs", member: true)
    get "/api/v1/my/projects/#{@project.id}/card_tables/#{other_table.id}"
    assert_response :not_found

    foreign = card(work(other_table), "Là-bas", project: other)
    get "/api/v1/my/projects/#{@project.id}/cards/#{foreign.id}"
    assert_response :not_found
    get "/api/v1/my/projects/#{@project.id}/card_columns/#{work(other_table).id}"
    assert_response :not_found

    jetee = card(work, "Jetée")
    jetee.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{@project.id}/cards/#{jetee.id}"
    assert_response :not_found

    c = card(work, "Avec sous-tâche", subtasks: [ { title: "Étape" } ])
    get "/api/v1/my/projects/#{@project.id}/cards/#{c.children.first.id}"
    assert_response :not_found

    @project.tools.find_by(kind: "card_table").update!(enabled: false)
    get "/api/v1/my/projects/#{@project.id}/card_tables/#{@table.id}"
    assert_response :not_found
  end

  test "closed Academy session and a hub I am not in: 404; no session: 401" do
    academy, table = project("Session fermée", kind: "academy")
    get "/api/v1/my/projects/#{academy.id}/card_tables/#{table.id}"
    assert_response :not_found

    secret, secret_table = project("Secret", hub: hubs(:catalunya))
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{secret.id}/card_tables/#{secret_table.id}"
    assert_response :not_found

    reset!
    get "/api/v1/my/projects/#{@project.id}/card_tables/#{@table.id}"
    assert_response :unauthorized
  end

  test "a reader of an invite-only project reads, gets no people, and every write is refused" do
    closed, table = project("Fermé")
    c = card(work(table), "Lire seulement", project: closed)
    page = read(table, project: closed)
    assert_not page.dig("projet", "writable")
    assert_equal [], page["personnes"]

    [
      [ :post, "/api/v1/card_tables/#{table.id}/columns", { title: "Intrus" } ],
      [ :post, "/api/v1/card_columns/#{work(table).id}/cards", { title: "Intrus" } ],
      [ :patch, "/api/v1/cards/#{c.id}", { title: "Intrus" } ],
      [ :patch, "/api/v1/recordings/#{c.id}/column", { card_column_id: done(table).id } ],
      [ :post, "/api/v1/my/projects/#{closed.id}/card_columns/#{work(table).id}/collapse", {} ]
    ].each do |verb, path, body|
      write verb, path, body, hub: @hub
      assert_includes [ 403, 404 ], response.status, "#{verb} #{path}"
    end
    assert_equal "Lire seulement", c.reload.title
  end

  test "the gestures the screen takes from existing doors: column, card, move with position, subtasks" do
    write :post, "/api/v1/card_tables/#{@table.id}/columns", { title: "Semis" }
    assert_response :created
    semis = columns.find { _1.title == "Semis" }
    assert_operator semis.position, :<, done.position

    write :post, "/api/v1/card_columns/#{semis.id}/cards", { title: "Poireaux", due_on: "2026-12-01", assignee_ids: [ @me.id ],
                                                             subtasks: [ { title: "Acheter les graines" } ] }
    assert_response :created
    c = Recording.find_by!(title: "Poireaux")
    assert_equal 1, c.children.where(recordable_type: "Todo").count

    autre = card(semis, "Salades")
    write :patch, "/api/v1/recordings/#{autre.id}/column", { card_column_id: semis.id, position: 0 }
    assert_response :success
    assert_equal [ "Salades", "Poireaux" ], semis.children.where(recordable_type: "Card").order(:position).map(&:title)

    write :patch, "/api/v1/recordings/#{c.id}/column", { card_column_id: done.id }
    assert_response :success
    assert c.reload.recordable.done?

    write :post, "/api/v1/recordings/#{c.id}/subtasks", { title: "Semer" }
    assert_response :success
    write :patch, "/api/v1/cards/#{c.id}", { due_on: "", assignee_ids: [] }
    assert_response :success
    assert_nil c.reload.recordable.due_on
    assert_empty c.recordable.assignees
  end
end
