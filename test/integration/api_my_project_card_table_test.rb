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
    in_progress = work
    c = card(in_progress, "Tailler les pommiers", due_on: Date.new(2026, 12, 20), assignee_ids: [ @me.id ],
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

    col = page["colonnes"].find { _1["id"] == in_progress.id }
    row = col["cartes"].first
    assert_equal "Tailler les pommiers", row["title"]
    assert_equal "2026-12-20", row["due_on"]
    assert_equal({ "total" => 2, "done" => 1 }, row["sous_taches"])
    assert_equal [ @me.id ], row["assignees"].map { _1["id"] }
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
    archived = page["colonnes_archivees"].sole
    assert_equal [ extra.id, "Hiver", 2 ], archived.values_at("id", "name", "cartes")
    assert archived["archived_at"].present?
    assert_not_includes page["colonnes"].map { _1["id"] }, extra.id

    write(:post, "/api/v1/recordings/#{extra.id}/restore")
    assert_response :success
    page = read
    assert_equal 0, page["archivees"]
    assert_empty page["colonnes_archivees"]
    reopened = page["colonnes"].find { _1["id"] == extra.id }
    assert_equal %w[Tailler Pailler].sort, reopened["cartes"].map { _1["title"] }.sort
  end

  test "an archived column counts only the cards that reopening brings back" do
    extra = backstage { CardColumn.add_to!(@table, creator: @other, title: "Hiver") }
    single = card(extra, "Rangée avant")
    card(extra, "Tailler")
    backstage { single.update!(status: "archived", archived_at: 2.days.ago) }
    backstage { extra.archive_with_children! }
    other = backstage { CardColumn.add_to!(@table, creator: @other, title: "Été") }
    card(other, "Arroser")
    backstage { other.archive_with_children! }

    rows = read["colonnes_archivees"].to_h { [ _1["name"], _1["cartes"] ] }
    assert_equal({ "Hiver" => 1, "Été" => 1 }, rows)
  end

  test "archived columns of another table or project are never listed" do
    other_project, other_table = project("Potager", member: true)
    extra = backstage { CardColumn.add_to!(other_table, creator: @other, title: "Secrète") }
    backstage { extra.archive_with_children! }

    assert_empty read["colonnes_archivees"]
    assert_equal 1, read(other_table, project: other_project)["colonnes_archivees"].size
  end

  test "on hold cards carry their state, and the collapse is mine alone" do
    in_progress = work
    backstage { in_progress.recordable.update!(on_hold_enabled: true) }
    c = card(in_progress, "Attendre la pluie")
    backstage { c.recordable.move_to!(in_progress, actor: @other, on_hold: true) }

    col = read["colonnes"].find { _1["id"] == in_progress.id }
    assert col["on_hold_enabled"]
    assert col["cartes"].first["on_hold"]
    assert_not col["collapsed"]

    write :post, "/api/v1/my/projects/#{@project.id}/card_columns/#{in_progress.id}/collapse"
    assert_response :success
    assert JSON.parse(response.body)["collapsed"]
    assert read["colonnes"].find { _1["id"] == in_progress.id }["collapsed"]
    write :post, "/api/v1/my/projects/#{@project.id}/card_columns/#{in_progress.id}/collapse"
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
    the_card = JSON.parse(response.body).dig("project_card_column", "colonne", "cartes").first
    assert_nil the_card["completed_at"]
    assert the_card["termine_le"].present?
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
    the_card = page["carte"]
    assert_equal "Greffer", the_card["title"]
    assert_equal "2026-11-02", the_card["due_on"]
    assert_equal [ @me.id ], the_card["assignees"].map { _1["id"] }
    assert_includes the_card["content_html"], "<strong>le guide</strong>"
    assert_not_includes the_card["content_html"], "<script"
    assert the_card["content_editable"]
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

    discarded = card(work, "Jetée")
    discarded.update_columns(status: "trashed")
    get "/api/v1/my/projects/#{@project.id}/cards/#{discarded.id}"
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
    seedling = columns.find { _1.title == "Semis" }
    assert_operator seedling.position, :<, done.position

    write :post, "/api/v1/card_columns/#{seedling.id}/cards", { title: "Poireaux", due_on: "2026-12-01", assignee_ids: [ @me.id ],
                                                             subtasks: [ { title: "Acheter les graines" } ] }
    assert_response :created
    c = Recording.find_by!(title: "Poireaux")
    assert_equal 1, c.children.where(recordable_type: "Todo").count

    other = card(seedling, "Salades")
    write :patch, "/api/v1/recordings/#{other.id}/column", { card_column_id: seedling.id, position: 0 }
    assert_response :success
    assert_equal [ "Salades", "Poireaux" ], seedling.children.where(recordable_type: "Card").order(:position).map(&:title)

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

  test "les étapes d'une carte se naissent avec échéance et assignés, se corrigent en place et se réordonnent" do
    c = card(work, "Planter")
    write :post, "/api/v1/recordings/#{c.id}/subtasks", { title: "Creuser", due_on: "2026-12-05", assignee_ids: [ @me.id ] }
    assert_response :created
    write :post, "/api/v1/recordings/#{c.id}/subtasks", { title: "Arroser" }
    assert_response :created
    dig, water = c.children.where(recordable_type: "Todo").order(:position, :id).to_a
    assert_equal "Creuser", dig.title
    assert_equal Date.new(2026, 12, 5), dig.recordable.due_on
    assert_equal [ @me.id ], dig.recordable.assignees.map(&:id)

    # La page donne les personnes qu'on peut assigner et chaque étape avec ses champs.
    get "/api/v1/my/projects/#{@project.id}/cards/#{c.id}"
    page = JSON.parse(response.body)["project_card"]
    assert_includes page["personnes"].map { _1["id"] }, @me.id
    assert_equal [ "Creuser", "Arroser" ], page["sous_taches"].map { _1["title"] }
    assert_equal "2026-12-05", page["sous_taches"].first["due_on"]

    write :patch, "/api/v1/todos/#{dig.id}", { title: "Creuser les trous", due_on: "", assignee_ids: [] }
    assert_response :success
    assert_equal "Creuser les trous", dig.reload.title
    assert_nil dig.recordable.due_on
    assert_empty dig.recordable.assignees

    write :patch, "/api/v1/recordings/#{c.id}/subtasks/reorder",
          { order: [ { id: water.id, position: 0 }, { id: dig.id, position: 1 } ] }
    assert_response :no_content
    get "/api/v1/my/projects/#{@project.id}/cards/#{c.id}"
    assert_equal [ "Arroser", "Creuser les trous" ], JSON.parse(response.body).dig("project_card", "sous_taches").map { _1["title"] }
  end

  test "les étapes d'une carte d'un projet qu'on ne fait que lire : ni édition, ni ajout, ni ordre" do
    closed, table = project("Fermé pour les étapes")
    c = card(work(table), "Lire seulement", project: closed, subtasks: [ { title: "Étape A" }, { title: "Étape B" } ])
    a, b = c.children.where(recordable_type: "Todo").order(:position, :id).to_a
    [
      [ :patch, "/api/v1/todos/#{a.id}", { title: "Intrus", due_on: "2026-12-05" } ],
      [ :post, "/api/v1/recordings/#{c.id}/subtasks", { title: "Intrus" } ],
      [ :patch, "/api/v1/recordings/#{c.id}/subtasks/reorder", { order: [ { id: a.id, position: 5 }, { id: b.id, position: 0 } ] } ]
    ].each do |verb, path, body|
      write verb, path, body
      assert_includes [ 403, 404 ], response.status, "#{verb} #{path}"
    end
    assert_equal "Étape A", a.reload.title
    assert_nil a.recordable.due_on
    assert_equal [ "Étape A", "Étape B" ], c.children.where(recordable_type: "Todo").order(:position, :id).map(&:title)
  end

  test "une étape d'un autre hub ne se corrige pas par la porte du hub courant" do
    secret, table = project("Autre hub", hub: hubs(:catalunya), member: true)
    c = card(work(table), "Ailleurs", project: secret, subtasks: [ { title: "Étape" } ])
    step = c.children.where(recordable_type: "Todo").sole
    write :patch, "/api/v1/todos/#{step.id}", { title: "Intrus" }, hub: @hub
    assert_includes [ 403, 404 ], response.status
    assert_equal "Étape", step.reload.title
  end

  def envoi(user: @me, hub: @hub, octets: "carte du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: "carte.txt", byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  def erreur = JSON.parse(response.body).dig("error", "code")

  test "les notes d'une carte gardent leurs fichiers joints, en prennent de neufs et les retirent" do
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    c = card(work, "Greffer", content: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))

    get "/api/v1/my/projects/#{@project.id}/cards/#{c.id}"
    the_card = JSON.parse(response.body).dig("project_card", "carte")
    assert the_card["content_editable"]
    assert_equal 1, Nokogiri::HTML5.fragment(the_card["content_source_html"]).css("action-text-attachment[sgid][filename='plan.png']").size

    write :patch, "/api/v1/cards/#{c.id}", { content: the_card["content_source_html"] + %(<action-text-attachment signed-id="#{envoi}"></action-text-attachment>) }
    assert_response :success
    assert_equal %w[plan.png carte.txt], c.recordable.reload.content.body.attachments.map { _1.attachable.filename.to_s }

    write :patch, "/api/v1/cards/#{c.id}", { content: "<p>Sans pièce</p>" }
    assert_response :success
    assert_equal 0, c.recordable.reload.content.body.attachments.size

    write :patch, "/api/v1/cards/#{c.id}", { content: %(<action-text-attachment signed-id="#{envoi(user: @other)}"></action-text-attachment>) }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur
  end

  test "le filtre des pièces d'une carte ne se contourne pas : sgid d'ailleurs, figure Trix, url javascript" do
    c = card(work, "Greffer")
    foreign = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "secret.png", content_type: "image/png")
    sgid = foreign.attachable_sgid
    {
      "sgid d'ailleurs" => %(<p>a</p><action-text-attachment sgid="#{sgid}"></action-text-attachment>),
      "figure data-trix-attachment" => %(<p>b</p><figure data-trix-attachment='{"sgid":"#{sgid}","contentType":"image/png"}'></figure>),
      "url javascript" => %(<p>c</p><action-text-attachment url="javascript:alert(1)" content-type="image/png"></action-text-attachment>)
    }.each do |item, body|
      write :patch, "/api/v1/cards/#{c.id}", { content: body }
      assert_response :success, item
      assert_equal 0, c.reload.recordable.content.body.attachments.size, "#{item} : aucune pièce attachée"
      assert_not_includes c.recordable.content.to_s, "secret.png", item
    end
  end

  test "création d'une carte : un sgid d'un autre corps n'est pas attaché, un fichier d'un autre est refusé" do
    foreign = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "secret.png", content_type: "image/png")
    write :post, "/api/v1/card_columns/#{work.id}/cards", { title: "Neuve", content: %(<p>a</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>) }
    assert_response :created
    c = Recording.where(recordable_type: "Card", title: "Neuve").last
    assert_equal 0, c.recordable.content.body.attachments.size
    assert_not_includes c.recordable.content.to_s, "secret.png"
    write :post, "/api/v1/card_columns/#{work.id}/cards", { title: "Refusée", content: %(<action-text-attachment signed-id="#{envoi(user: @other)}"></action-text-attachment>) }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", erreur
  end

  test "des notes à pièce non-fichier (filet) s'offrent à l'éditeur de l'app, avec leur pièce" do
    c = card(work, "Greffer", content: "<p>Avant</p>")
    ActionText::RichText.where(record: c.recordable).update_all(
      body: %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>)
    )
    get "/api/v1/my/projects/#{@project.id}/cards/#{c.id}"
    the_card = JSON.parse(response.body).dig("project_card", "carte")
    assert the_card["content_editable"]
    assert_includes the_card["content_source_html"], "horizontal-divider"
  end

  test "des notes avec une vidéo brute s'éditent : la vidéo ressort intacte, une balise brute du client est retirée" do
    c = card(work, "Greffer", content: "<p>Avant</p>")
    ActionText::RichText.where(record: c.recordable).update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    get "/api/v1/my/projects/#{@project.id}/cards/#{c.id}"
    the_card = JSON.parse(response.body).dig("project_card", "carte")
    assert the_card["content_editable"]
    assert_includes the_card["content_source_html"], "<bloc-garde"
    assert_not_includes the_card["content_source_html"], "<video"
    write :patch, "/api/v1/cards/#{c.id}", { title: "Autre", content: the_card["content_source_html"].sub("Avant", "Après") }
    assert_response :success
    assert_equal "Autre", c.reload.title
    assert_includes c.recordable.reload.content.body.to_html, "Après"
    assert_includes c.recordable.content.body.to_html, %(<video src="https://exemple.org/v.mp4"></video>)
    write :patch, "/api/v1/cards/#{c.id}", { content: %(<p>Neuf</p><iframe src="https://exemple.org/c"></iframe>) }
    assert_response :success
    assert_no_match(/<iframe|<video/, c.recordable.reload.content.body.to_html)
  end

  # 2e relecture #292 : assigner quelqu'un qui ne voit pas le projet lui poserait
  # une Notification (et un push) avec le titre. Refusé AVANT toute écriture,
  # comme PATCH /recordings/:id/assignees.
  def personne!(first_name, hub:)
    user = User.create!(email_address: "#{first_name.downcase}@exemple.org", first_name: first_name, last_name: "Exemple",
                        password: "secret-secret-1")
    hub.memberships.create!(user: user, role: "member")
    user
  end

  def tache_du_projet(title)
    backstage do
      root = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @other).root_recording
      list = Recording.compose!(bucket: @project, creator: @other, parent: root, recordable: Todolist.new, title: "Liste")
      Recording.compose!(bucket: @project, creator: @other, parent: list, recordable: Todo.new, title: title)
    end
  end

  test "PATCH /todos/:id refuse un utilisateur d'un autre hub : 422, aucune assignation, aucune notification" do
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    t = tache_du_projet("Tailler")
    assert_no_difference -> { Notification.where(recipient: foreign).count } do
      write :patch, "/api/v1/todos/#{t.id}", { assignee_ids: [ foreign.id ] }
    end
    assert_response :unprocessable_content
    assert_equal "not_project_members", erreur
    assert_equal [ foreign.id ], JSON.parse(response.body).dig("error", "user_ids")
    assert_empty t.reload.recordable.assignee_ids
  end

  test "PATCH /todos/:id refuse aussi un étranger glissé dans les sous-tâches à ajouter, sans rien écrire" do
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    t = tache_du_projet("Tailler")
    assert_no_difference -> { t.children.count } do
      write :patch, "/api/v1/todos/#{t.id}", { title: "Renommée", subtask_titles: [ "Affûter" ], subtask_assignee_ids: [ foreign.id ] }
    end
    assert_response :unprocessable_content
    assert_equal "not_project_members", erreur
    assert_equal "Tailler", t.reload.title
    assert_equal 0, Notification.where(recipient: foreign).count
  end

  test "POST /recordings/:id/subtasks refuse un utilisateur d'un autre hub : 422, aucune sous-tâche, aucune notification" do
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    c = card(work, "Planter")
    assert_no_difference -> { c.children.where(recordable_type: "Todo").count } do
      assert_no_difference -> { Notification.where(recipient: foreign).count } do
        write :post, "/api/v1/recordings/#{c.id}/subtasks", { title: "Creuser", assignee_ids: [ foreign.id ] }
      end
    end
    assert_response :unprocessable_content
    assert_equal "not_project_members", erreur
    assert_equal [ foreign.id ], JSON.parse(response.body).dig("error", "user_ids")
  end

  test "un assigné déjà présent qui a quitté le projet reste accepté au renvoi, un nouvel intrus non" do
    gone = personne!("Partie", hub: @hub) # membre du hub, pas du projet fermé
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    t = tache_du_projet("Tailler")
    t.recordable.update!(assignee_ids: [ gone.id ])

    write :patch, "/api/v1/todos/#{t.id}", { title: "Tailler tôt", assignee_ids: [ gone.id, @me.id ] }
    assert_response :success
    assert_equal [ gone.id, @me.id ].sort, t.reload.recordable.assignee_ids.sort

    write :patch, "/api/v1/todos/#{t.id}", { assignee_ids: [ gone.id, @me.id, foreign.id ] }
    assert_response :unprocessable_content
    assert_equal [ foreign.id ], JSON.parse(response.body).dig("error", "user_ids")
    assert_equal [ gone.id, @me.id ].sort, t.reload.recordable.assignee_ids.sort
  end

  # 3e relecture #292 : les portes de l'écran carte (carte, sous-tâche de carte,
  # assignation en masse) passent par la même borne que les tâches.
  test "POST /card_columns/:id/cards refuse un utilisateur d'un autre hub : 422, aucune carte, aucune notification" do
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    assert_no_difference -> { Recording.where(bucket: @project, recordable_type: "Card").count } do
      assert_no_difference -> { Notification.where(recipient: foreign).count } do
        write :post, "/api/v1/card_columns/#{work.id}/cards", { title: "Planter", assignee_ids: [ foreign.id ] }
      end
    end
    assert_response :unprocessable_content
    assert_equal "not_project_members", erreur
    assert_equal [ foreign.id ], JSON.parse(response.body).dig("error", "user_ids")
    assert_empty TodoAssignment.where(user: foreign)
    assert_empty CardAssignment.where(user: foreign)
  end

  test "POST /card_columns/:id/cards refuse aussi un étranger glissé dans une sous-tâche, sans rien écrire" do
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    assert_no_difference -> { Recording.where(bucket: @project, recordable_type: %w[Card Todo]).count } do
      assert_no_difference -> { Notification.where(recipient: foreign).count } do
        write :post, "/api/v1/card_columns/#{work.id}/cards",
              { title: "Planter", subtasks: [ { title: "Creuser", assignee_ids: [ foreign.id ] } ] }
      end
    end
    assert_response :unprocessable_content
    assert_equal "not_project_members", erreur
    assert_empty TodoAssignment.where(user: foreign)
  end

  test "PATCH /cards/:id refuse un utilisateur d'un autre hub : 422, aucune assignation, aucune notification" do
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    c = card(work, "Planter")
    assert_no_difference -> { Notification.where(recipient: foreign).count } do
      write :patch, "/api/v1/cards/#{c.id}", { title: "Renommée", assignee_ids: [ foreign.id ] }
    end
    assert_response :unprocessable_content
    assert_equal "not_project_members", erreur
    assert_equal "Planter", c.reload.title
    assert_empty c.recordable.assignee_ids
  end

  test "PATCH /cards/:id garde un assigné déjà présent qui a quitté le projet, refuse un nouvel intrus" do
    gone = personne!("Partie", hub: @hub)
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    c = card(work, "Planter")
    c.recordable.update!(assignee_ids: [ gone.id ])

    write :patch, "/api/v1/cards/#{c.id}", { assignee_ids: [ gone.id, @me.id ] }
    assert_response :success
    assert_equal [ gone.id, @me.id ].sort, c.reload.recordable.assignee_ids.sort

    write :patch, "/api/v1/cards/#{c.id}", { assignee_ids: [ gone.id, foreign.id ] }
    assert_response :unprocessable_content
    assert_equal [ foreign.id ], JSON.parse(response.body).dig("error", "user_ids")
    assert_equal [ gone.id, @me.id ].sort, c.reload.recordable.assignee_ids.sort
  end

  test "POST /todosets/:id/todos/bulk assign refuse un utilisateur d'un autre hub : 422, aucune assignation, aucune notification" do
    foreign = personne!("Etrangere", hub: hubs(:catalunya))
    a = tache_du_projet("Tailler")
    b = tache_du_projet("Greffer")
    todoset = a.parent.parent
    assert_no_difference -> { Notification.where(recipient: foreign).count } do
      write :post, "/api/v1/todosets/#{todoset.id}/todos/bulk",
            { bulk_action: "assign", ids: [ a.id, b.id ], assignee_ids: [ @me.id, foreign.id ] }
    end
    assert_response :unprocessable_content
    assert_equal "not_project_members", erreur
    assert_equal [ foreign.id ], JSON.parse(response.body).dig("error", "user_ids")
    assert_empty a.reload.recordable.assignee_ids
    assert_empty b.reload.recordable.assignee_ids
  end
end
