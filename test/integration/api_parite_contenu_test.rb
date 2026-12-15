require "test_helper"

# Parité interface ↔ API (MCP, 2026-10-05) — domaine « contenu ».
#
# Chaque porte ajoutée appelle la MÊME méthode de modèle que son écran. Par
# endpoint : un cas nominal dont l'EFFET EN BASE est vérifié, et un refus
# (scope, admin, accès projet ou 404) — c'est la garde qui fait la parité,
# autant que le geste.
class ApiPariteContenuTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)   # admin de wallonie
    @autre = users(:two)  # membre de wallonie
    @hub = hubs(:wallonie)
    @auth = auth_for(@user)
    @auth_autre = auth_for(@autre)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                  recordable: Message.new, title: "Point météo")
    @todoset = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    @list = Todolist.add_to!(@todoset, creator: @user, title: "Semis")
    @todo = TodoComposer.add!(@list, creator: @user, attrs: { title: "Arroser" })
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    @work_column = @table.children.where(recordable_type: "CardColumn").order(:position).second
  end

  def auth_for(user, scopes: %w[projecto])
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")

  # ── Socle : le scope projecto est exigé ─────────────────────────────────────

  test "sans le scope projecto, le domaine refuse" do
    sans = auth_for(@user, scopes: %w[administratio])
    post "/api/v1/recordings/#{@message.id}/close_comments", headers: sans, as: :json
    assert_response :forbidden
    assert_equal "insufficient_scope", error_code
    assert_not @message.reload.comments_closed?
  end

  # ── Gestes de spine ─────────────────────────────────────────────────────────

  test "clore puis rouvrir les commentaires" do
    post "/api/v1/recordings/#{@message.id}/close_comments", headers: @auth, as: :json
    assert_response :success
    assert @message.reload.comments_closed?

    post "/api/v1/recordings/#{@message.id}/reopen_comments", headers: @auth, as: :json
    assert_response :success
    assert_not @message.reload.comments_closed?
  end

  test "clore les commentaires d'un projet qu'on ne fait que lire : 403" do
    post "/api/v1/recordings/#{@message.id}/close_comments", headers: @auth_autre, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_not @message.reload.comments_closed?
  end

  test "abonner puis désabonner un tiers qui voit le recording" do
    @project.project_memberships.create!(user: @autre)
    post "/api/v1/recordings/#{@message.id}/subscribers", params: { user_id: @autre.id }, headers: @auth, as: :json
    assert_response :created
    assert @message.subscriptions.exists?(user: @autre)

    delete "/api/v1/recordings/#{@message.id}/subscribers/#{@autre.id}", headers: @auth, as: :json
    assert_response :success
    assert_not @message.subscriptions.exists?(user: @autre)
  end

  test "abonner quelqu'un qui ne voit pas le recording : 403 not_a_viewer" do
    assert_no_difference -> { @message.subscriptions.count } do
      post "/api/v1/recordings/#{@message.id}/subscribers", params: { user_id: 0 }, headers: @auth, as: :json
    end
    assert_response :forbidden
    assert_equal "not_a_viewer", error_code
  end

  test "désabonner quelqu'un d'inconnu : 403 not_a_viewer" do
    delete "/api/v1/recordings/#{@message.id}/subscribers/0", headers: @auth, as: :json
    assert_response :forbidden
    assert_equal "not_a_viewer", error_code
  end

  test "obtenir puis désactiver le lien public" do
    post "/api/v1/recordings/#{@message.id}/public_link", params: { include_comments: true }, headers: @auth, as: :json
    assert_response :created
    link = @message.reload.public_link
    assert link.active
    assert link.include_comments
    assert_includes json.dig("public_link", "url"), link.token

    patch "/api/v1/recordings/#{@message.id}/public_link", params: { active: false }, headers: @auth, as: :json
    assert_response :success
    assert_not link.reload.active
  end

  test "modifier un lien public qui n'existe pas : 404" do
    patch "/api/v1/recordings/#{@message.id}/public_link", params: { active: true }, headers: @auth, as: :json
    assert_response :not_found
    assert_equal "public_link_not_found", error_code
  end

  test "poser puis retirer « À suivre », idempotents" do
    2.times { post "/api/v1/recordings/#{@todo.id}/up_next", headers: @auth, as: :json }
    assert_response :created
    assert_equal 1, UpNextItem.where(user: @user, recording: @todo).count

    delete "/api/v1/recordings/#{@todo.id}/up_next", headers: @auth, as: :json
    assert_response :success
    assert_not UpNextItem.exists?(user: @user, recording: @todo)
  end

  test "« À suivre » sur un recording invisible : 404" do
    post "/api/v1/recordings/#{@todo.id}/up_next", headers: @auth_autre, as: :json
    assert_response :not_found
  end

  # ── Sous-tâches ─────────────────────────────────────────────────────────────

  test "ajouter, réordonner et jeter une sous-tâche" do
    post "/api/v1/recordings/#{@todo.id}/subtasks", params: { title: "Remplir l'arrosoir" }, headers: @auth, as: :json
    assert_response :created
    sub = @todo.children.where(recordable_type: "Todo").sole
    assert_equal "Remplir l'arrosoir", sub.title

    patch "/api/v1/recordings/#{@todo.id}/subtasks/reorder", params: { order: [ { id: sub.id, position: 5 } ] },
                                                             headers: @auth, as: :json
    assert_response :no_content
    assert_equal 5, sub.reload.position

    delete "/api/v1/recordings/#{@todo.id}/subtasks/#{sub.id}", headers: @auth, as: :json
    assert_response :no_content
    assert_equal "trashed", sub.reload.status
  end

  test "une sous-tâche sous un message : 404 (type borné)" do
    post "/api/v1/recordings/#{@message.id}/subtasks", params: { title: "x" }, headers: @auth, as: :json
    assert_response :not_found
  end

  # ── Messages ────────────────────────────────────────────────────────────────

  test "publier un message dans un tableau" do
    assert_difference -> { @board.children.where(recordable_type: "Message").count }, 1 do
      post "/api/v1/message_boards/#{@board.id}/messages", params: { title: "Récolte", body: "<div>Demain</div>" },
                                                           headers: @auth, as: :json
    end
    assert_response :created
    assert_equal "Récolte", json.dig("recording", "title")
  end

  test "programmer un message crée un brouillon daté" do
    assert_difference -> { @user.drafts.count }, 1 do
      post "/api/v1/message_boards/#{@board.id}/messages",
           params: { title: "Plus tard", body: "x", commit_action: "schedule", publish_at: 2.days.from_now.iso8601 },
           headers: @auth, as: :json
    end
    assert_response :created
    assert @user.drafts.order(:created_at).last.scheduled?
  end

  test "programmer sans date : 422" do
    post "/api/v1/message_boards/#{@board.id}/messages", params: { title: "x", commit_action: "schedule" },
                                                         headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "publish_at_required", error_code
  end

  test "publier dans un projet qu'on ne fait que lire : refusé" do
    assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
      post "/api/v1/message_boards/#{@board.id}/messages", params: { title: "Intrus" }, headers: @auth_autre, as: :json
    end
    assert_includes [ 403, 404 ], response.status
  end

  test "corriger son message" do
    patch "/api/v1/messages/#{@message.id}", params: { title: "Point météo (corrigé)" }, headers: @auth, as: :json
    assert_response :success
    assert_equal "Point météo (corrigé)", @message.reload.title
  end

  test "corriger le message d'un autre sans être admin : refusé" do
    @project.project_memberships.create!(user: @autre)
    patch "/api/v1/messages/#{@message.id}", params: { title: "Piraté" }, headers: @auth_autre, as: :json
    assert_response :forbidden
    assert_equal "Point météo", @message.reload.title
  end

  test "épingler puis désépingler un message" do
    post "/api/v1/messages/#{@message.id}/pin", headers: @auth, as: :json
    assert_response :created
    assert @message.reload.recordable.pinned?

    delete "/api/v1/messages/#{@message.id}/pin", headers: @auth, as: :json
    assert_response :success
    assert_not @message.reload.recordable.pinned?
  end

  test "épingler un id qui n'est pas un message : 404" do
    post "/api/v1/messages/#{@todo.id}/pin", headers: @auth, as: :json
    assert_response :not_found
  end

  # ── Catégories de messages ──────────────────────────────────────────────────

  test "lister, ajouter, renommer, supprimer une catégorie" do
    get "/api/v1/message_boards/#{@board.id}/categories", headers: @auth, as: :json
    assert_response :success

    post "/api/v1/message_boards/#{@board.id}/categories", params: { name: "Récoltes", emoji: "🧺" },
                                                           headers: @auth, as: :json
    assert_response :created
    category = MessageCategory.find(json.dig("category", "id"))
    assert_equal @project.id, category.bucket_id

    patch "/api/v1/message_boards/#{@board.id}/categories/#{category.id}", params: { name: "Moissons" },
                                                                           headers: @auth, as: :json
    assert_response :success
    assert_equal "Moissons", category.reload.name

    delete "/api/v1/message_boards/#{@board.id}/categories/#{category.id}", headers: @auth, as: :json
    assert_response :no_content
    assert_not MessageCategory.exists?(category.id)
  end

  test "ajouter une catégorie dans un projet en lecture seule : refusé" do
    assert_no_difference -> { MessageCategory.count } do
      post "/api/v1/message_boards/#{@board.id}/categories", params: { name: "Intrus" }, headers: @auth_autre, as: :json
    end
    assert_includes [ 403, 404 ], response.status
  end

  # ── Brouillons ──────────────────────────────────────────────────────────────

  test "brouillon : créer, corriger, programmer, défaire, partager, publier" do
    post "/api/v1/drafts", params: { title: "Idée", body: "<div>À mûrir</div>", message_board_id: @board.id },
                           headers: @auth, as: :json
    assert_response :created
    draft = @user.drafts.find(json.dig("draft", "id"))
    assert_equal @board.id, draft.message_board_recording_id

    patch "/api/v1/drafts/#{draft.id}", params: { title: "Idée mûre", publish_at: 1.day.from_now.iso8601 },
                                        headers: @auth, as: :json
    assert_response :success
    assert_equal "Idée mûre", draft.reload.title
    assert draft.scheduled?

    post "/api/v1/drafts/#{draft.id}/unschedule", headers: @auth, as: :json
    assert_not draft.reload.scheduled?

    post "/api/v1/drafts/#{draft.id}/share", headers: @auth, as: :json
    assert draft.reload.shared?

    get "/api/v1/drafts", headers: @auth, as: :json
    assert_includes json["drafts"].map { |d| d["id"] }, draft.id

    assert_difference -> { @board.children.where(recordable_type: "Message").count }, 1 do
      post "/api/v1/drafts/#{draft.id}/publish", headers: @auth, as: :json
    end
    assert_response :created
  end

  test "un brouillon partagé se lit par son jeton, avec l'accès au projet de destination" do
    draft = @user.drafts.create!(hub: @hub, kind: "message", message_board_recording: @board,
                                 title: "À relire", body: "<div>Le corps à relire</div>")
    post "/api/v1/drafts/#{draft.id}/share", headers: @auth, as: :json
    assert_response :success
    assert_equal "http://www.example.com/app/brouillons/partage/#{draft.reload.share_token}?hub=#{@hub.id}", json["url"]

    # Un membre du projet le lit.
    @project.project_memberships.create!(user: @autre)
    get "/api/v1/drafts/shared/#{draft.share_token}", headers: @auth_autre, as: :json
    assert_response :success
    assert_equal "À relire", json.dig("draft", "title")
    assert_includes json.dig("draft", "body_html"), "Le corps à relire"
    assert_equal "Annonces", json.dig("draft", "destination", "title")
    assert_equal @project.name, json.dig("draft", "destination", "project")
    assert_nil json["draft"]["share_token"]
  end

  test "un brouillon partagé : 404 sans accès au projet, jeton bidon ou brouillon sans destination" do
    draft = @user.drafts.create!(hub: @hub, kind: "message", message_board_recording: @board,
                                 title: "Confidentiel", body: "<div>x</div>")
    draft.share!
    # @autre n'est pas membre du projet (invite_only).
    get "/api/v1/drafts/shared/#{draft.share_token}", headers: @auth_autre, as: :json
    assert_response :not_found
    assert_no_match "Confidentiel", response.body

    get "/api/v1/drafts/shared/pas-un-jeton", headers: @auth, as: :json
    assert_response :not_found

    orphelin = @user.drafts.create!(hub: @hub, kind: "message", title: "Orphelin", body: "<div>x</div>")
    orphelin.share!
    get "/api/v1/drafts/shared/#{orphelin.share_token}", headers: @auth, as: :json
    assert_response :not_found
  end

  test "le brouillon d'un autre : 404" do
    draft = @user.drafts.create!(hub: @hub, title: "Privé", body: "x")
    delete "/api/v1/drafts/#{draft.id}", headers: @auth_autre, as: :json
    assert_response :not_found
    assert Draft.exists?(draft.id)
  end

  test "supprimer son brouillon" do
    draft = @user.drafts.create!(hub: @hub, title: "Jetable", body: "x")
    delete "/api/v1/drafts/#{draft.id}", headers: @auth, as: :json
    assert_response :no_content
    assert_not Draft.exists?(draft.id)
  end

  test "publier un brouillon sans destination : 422" do
    draft = @user.drafts.create!(hub: @hub, title: "Sans toit", body: "x")
    post "/api/v1/drafts/#{draft.id}/publish", headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "needs_destination", error_code
  end

  # ── Docs et fichiers ─────────────────────────────────────────────────────────

  test "publier puis corriger un document (version gardée)" do
    post "/api/v1/vaults/#{@vault.id}/documents", params: { title: "Charte", body: "<div>v1</div>" },
                                                  headers: @auth, as: :json
    assert_response :created
    doc = Recording.find(json.dig("recording", "id"))
    assert_equal "Document", doc.recordable_type

    patch "/api/v1/documents/#{doc.id}", params: { body: "<div>v2</div>" }, headers: @auth, as: :json
    assert_response :success
    assert_includes doc.reload.recordable.body.to_plain_text, "v2"
    assert_equal "Charte", doc.title
  end

  test "un document en brouillon ne publie rien" do
    assert_no_difference -> { @vault.children.where(recordable_type: "Document").count } do
      post "/api/v1/vaults/#{@vault.id}/documents", params: { title: "Brouillon", body: "<div>À finir</div>", commit_action: "draft" },
                                                    headers: @auth, as: :json
    end
    assert_response :created
    assert_equal "document", @user.drafts.order(:created_at).last.kind
  end

  test "corriger un document par un id de message : 404" do
    patch "/api/v1/documents/#{@message.id}", params: { title: "x" }, headers: @auth, as: :json
    assert_response :not_found
  end

  test "ajouter puis corriger un lien cloud" do
    post "/api/v1/vaults/#{@vault.id}/cloud_links",
         params: { url: "https://docs.google.com/document/d/abc", title: "Plan" }, headers: @auth, as: :json
    assert_response :created
    link = Recording.find(json.dig("recording", "id"))
    assert_equal "CloudLink", link.recordable_type

    patch "/api/v1/cloud_links/#{link.id}", params: { url: "https://docs.google.com/document/d/xyz" },
                                            headers: @auth, as: :json
    assert_response :success
    assert_equal "https://docs.google.com/document/d/xyz", link.reload.recordable.url
  end

  test "un lien cloud dans un coffre en lecture seule : refusé" do
    post "/api/v1/vaults/#{@vault.id}/cloud_links", params: { url: "https://example.org/x" },
                                                    headers: @auth_autre, as: :json
    assert_includes [ 403, 404 ], response.status
  end

  test "ranger un coffre à la main et geste groupé de corbeille" do
    a = Document.post!(@vault, creator: @user, title: "A", body: "a")
    b = Document.post!(@vault, creator: @user, title: "B", body: "b")
    patch "/api/v1/vaults/#{@vault.id}/reorder", params: { ids: [ b.id, a.id ] }, headers: @auth, as: :json
    assert_response :no_content
    assert_operator b.reload.position.to_i, :<, a.reload.position.to_i

    post "/api/v1/vaults/#{@vault.id}/bulk", params: { bulk_action: "trash", ids: [ a.id ] }, headers: @auth, as: :json
    assert_response :success
    assert_equal "trashed", a.reload.status
  end

  test "geste groupé inconnu (download) : 422" do
    post "/api/v1/vaults/#{@vault.id}/bulk", params: { bulk_action: "download", ids: [ 1 ] }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "unknown_bulk_action", error_code
  end

  # ── Tableau de cartes ───────────────────────────────────────────────────────

  test "colonnes : créer, régler, réordonner, archiver" do
    post "/api/v1/card_tables/#{@table.id}/columns", params: { title: "Revue" }, headers: @auth, as: :json
    assert_response :created
    column = Recording.find(json.dig("recording", "id"))

    patch "/api/v1/card_columns/#{column.id}", params: { title: "Validation", color: "blue" }, headers: @auth, as: :json
    assert_response :success
    assert_equal "Validation", column.reload.title

    patch "/api/v1/card_tables/#{@table.id}/columns/reorder",
          params: { order: [ { id: column.id }, { id: @work_column.id } ] }, headers: @auth, as: :json
    assert_response :success
    assert_operator json["order"].index(column.id), :<, json["order"].index(@work_column.id)

    post "/api/v1/card_columns/#{column.id}/archive", headers: @auth, as: :json
    assert_response :success
    assert_equal "archived", column.reload.status
  end

  test "renommer la colonne « Terminé » : 403 column_locked" do
    done = @table.children.where(recordable_type: "CardColumn").order(:position).last
    patch "/api/v1/card_columns/#{done.id}", params: { title: "Fini" }, headers: @auth, as: :json
    assert_response :forbidden
    assert_equal "column_locked", error_code
  end

  test "jeter une colonne vide, refuser une colonne pleine" do
    Card.post!(@work_column, creator: @user, title: "Occupe")
    delete "/api/v1/card_columns/#{@work_column.id}", headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "column_not_empty", error_code

    vide = CardColumn.add_to!(@table, creator: @user, title: "Vide")
    delete "/api/v1/card_columns/#{vide.id}", headers: @auth, as: :json
    assert_response :no_content
    assert_equal "trashed", vide.reload.status
  end

  test "poser une carte avec sous-tâches, puis la corriger" do
    post "/api/v1/card_columns/#{@work_column.id}/cards",
         params: { title: "Tailler", subtasks: [ { title: "Affûter" }, { title: "" } ] }, headers: @auth, as: :json
    assert_response :created
    card = Recording.find(json.dig("recording", "id"))
    assert_equal [ "Affûter" ], card.children.where(recordable_type: "Todo").pluck(:title)

    patch "/api/v1/cards/#{card.id}", params: { title: "Tailler les haies" }, headers: @auth, as: :json
    assert_response :success
    assert_equal "Tailler les haies", card.reload.title
  end

  test "une carte dans une colonne d'un projet en lecture seule : refusé" do
    post "/api/v1/card_columns/#{@work_column.id}/cards", params: { title: "Intrus" }, headers: @auth_autre, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_not @work_column.children.where(recordable_type: "Card").exists?
  end

  # ── Tâches ──────────────────────────────────────────────────────────────────

  test "créer une tâche dans une liste et une tâche libre" do
    post "/api/v1/todolists/#{@list.id}/todos", params: { title: "Pailler", subtask_titles: [ "Broyer" ] },
                                                headers: @auth, as: :json
    assert_response :created
    todo = Recording.find(json.dig("recording", "id"))
    assert_equal @list.id, todo.parent_id
    assert_equal 1, todo.children.where(recordable_type: "Todo").count

    post "/api/v1/todosets/#{@todoset.id}/todos", params: { title: "Libre" }, headers: @auth, as: :json
    assert_response :created
    assert_equal @todoset.loose_todolist.id, Recording.find(json.dig("recording", "id")).parent_id
  end

  test "créer une tâche sans titre : 422" do
    post "/api/v1/todolists/#{@list.id}/todos", params: { title: " " }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "title_required", error_code
  end

  test "corriger une tâche par clé présente et la cocher" do
    patch "/api/v1/todos/#{@todo.id}", params: { title: "Arroser le soir", completed: true }, headers: @auth, as: :json
    assert_response :success
    assert_equal "Arroser le soir", @todo.reload.title
    assert @todo.recordable.completed?
  end

  test "corriger une tâche d'un projet en lecture seule : refusé" do
    patch "/api/v1/todos/#{@todo.id}", params: { title: "Piraté" }, headers: @auth_autre, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal "Arroser", @todo.reload.title
  end

  test "geste groupé : échéance, puis corbeille confirmée" do
    post "/api/v1/todosets/#{@todoset.id}/todos/bulk", params: { bulk_action: "due", ids: [ @todo.id ],
                                                                 due_on: "2026-12-01" }, headers: @auth, as: :json
    assert_response :success
    assert_equal Date.new(2026, 12, 1), @todo.reload.recordable.due_on

    post "/api/v1/todosets/#{@todoset.id}/todos/bulk", params: { bulk_action: "trash", ids: [ @todo.id ] },
                                                       headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "confirmation_required", error_code
    assert_equal "active", @todo.reload.status

    post "/api/v1/todosets/#{@todoset.id}/todos/bulk",
         params: { bulk_action: "trash", ids: [ @todo.id ], confirmed: true }, headers: @auth, as: :json
    assert_response :success
    assert_equal "trashed", @todo.reload.status
  end

  test "réordonner les tâches d'une liste" do
    autre = TodoComposer.add!(@list, creator: @user, attrs: { title: "Biner" })
    patch "/api/v1/todolists/#{@list.id}/todos/reorder",
          params: { order: [ { id: autre.id, position: 0 }, { id: @todo.id, position: 1 } ] }, headers: @auth, as: :json
    assert_response :no_content
    assert_equal [ 0, 1 ], [ autre.reload.position, @todo.reload.position ]
  end

  test "imbriquer puis désimbriquer une tâche" do
    hote = TodoComposer.add!(@list, creator: @user, attrs: { title: "Hôte" })
    post "/api/v1/todos/#{@todo.id}/nest", params: { host_id: hote.id }, headers: @auth, as: :json
    assert_response :success
    assert_equal hote.id, @todo.reload.parent_id

    post "/api/v1/todos/#{@todo.id}/unnest", headers: @auth, as: :json
    assert_response :success
    assert_equal @list.id, @todo.reload.parent_id
  end

  test "imbriquer une tâche sous elle-même : 422 nest_refused" do
    post "/api/v1/todos/#{@todo.id}/nest", params: { host_id: @todo.id }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "nest_refused", error_code
  end

  # ── Listes, groupes, outil, colline, modèles ────────────────────────────────

  test "créer, renommer, suivre sur la colline une liste" do
    post "/api/v1/todosets/#{@todoset.id}/todolists", params: { title: "Plantations" }, headers: @auth, as: :json
    assert_response :created
    list = Recording.find(json.dig("recording", "id"))

    patch "/api/v1/todolists/#{list.id}", params: { title: "Plantations d'automne" }, headers: @auth, as: :json
    assert_equal "Plantations d'automne", list.reload.title

    post "/api/v1/todolists/#{list.id}/hill", headers: @auth, as: :json
    assert list.reload.recordable.tracked_on_hill?
    delete "/api/v1/todolists/#{list.id}/hill", headers: @auth, as: :json
    assert_not list.reload.recordable.tracked_on_hill?
  end

  test "réordonner les listes ; un id étranger : 404" do
    deux = Todolist.add_to!(@todoset, creator: @user, title: "Deux")
    patch "/api/v1/todosets/#{@todoset.id}/todolists/reorder",
          params: { order: [ { id: deux.id, position: 0 }, { id: @list.id, position: 1 } ] }, headers: @auth, as: :json
    assert_response :no_content
    assert_equal 0, deux.reload.position

    patch "/api/v1/todosets/#{@todoset.id}/todolists/reorder", params: { order: [ { id: @message.id, position: 0 } ] },
                                                               headers: @auth, as: :json
    assert_response :not_found
  end

  test "groupes : créer, renommer, réordonner" do
    post "/api/v1/todolists/#{@list.id}/todo_groups", params: { title: "Potager" }, headers: @auth, as: :json
    assert_response :created
    group = Recording.find(json.dig("recording", "id"))
    assert_equal "TodoGroup", group.recordable_type

    patch "/api/v1/todo_groups/#{group.id}", params: { title: "Verger" }, headers: @auth, as: :json
    assert_equal "Verger", group.reload.title

    patch "/api/v1/todolists/#{@list.id}/todo_groups/reorder", params: { order: [ { id: group.id, position: 3 } ] },
                                                               headers: @auth, as: :json
    assert_response :no_content
    assert_equal 3, group.reload.position
  end

  test "une liste devient un groupe d'une autre liste, puis redevient une liste : même recording, tâches et commentaires suivent" do
    autre = Todolist.add_to!(@todoset, creator: @user, title: "Été")
    tache = Recording.compose!(bucket: @project, creator: @user, parent: autre, recordable: Todo.new, title: "Arroser")
    ancien_groupe = TodoGroup.add_to!(autre, creator: @user, title: "Bacs")
    sous_groupe = Recording.compose!(bucket: @project, creator: @user, parent: ancien_groupe, recordable: Todo.new, title: "Vider les bacs")
    commentaire = Recording.compose!(bucket: @project, creator: @user, parent: autre, recordable: Comment.new(body: "Bien vu"), title: "Comment")

    post "/api/v1/todolists/#{autre.id}/demote", params: { target_todolist_id: @list.id }, headers: @auth, as: :json
    assert_response :success
    autre.reload
    assert_equal "TodoGroup", autre.recordable_type
    assert_equal @list.id, autre.parent_id
    assert_equal "Été", autre.title
    assert_equal autre.id, tache.reload.parent_id
    assert_equal autre.id, commentaire.reload.parent_id
    # A group holds no groups: the list's own groups join the destination.
    assert_equal @list.id, ancien_groupe.reload.parent_id
    assert_equal ancien_groupe.id, sous_groupe.reload.parent_id

    post "/api/v1/todo_groups/#{autre.id}/promote", headers: @auth, as: :json
    assert_response :success
    autre.reload
    assert_equal "Todolist", autre.recordable_type
    assert_equal @todoset.id, autre.parent_id
    assert_equal autre.id, tache.reload.parent_id
  end

  test "une liste ne devient pas un groupe d'elle-même, ni d'une liste d'un autre outil" do
    post "/api/v1/todolists/#{@list.id}/demote", params: { target_todolist_id: @list.id }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "not_regroupable", json.dig("error", "code")
    assert_equal "Todolist", @list.reload.recordable_type
  end

  test "transformer une liste en groupe dans un projet en lecture seule : refusé" do
    autre = Todolist.add_to!(@todoset, creator: @user, title: "Été")
    post "/api/v1/todolists/#{autre.id}/demote", params: { target_todolist_id: @list.id }, headers: @auth_autre, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal "Todolist", autre.reload.recordable_type
  end

  test "créer un groupe dans un projet en lecture seule : refusé" do
    post "/api/v1/todolists/#{@list.id}/todo_groups", params: { title: "Intrus" }, headers: @auth_autre, as: :json
    assert_includes [ 403, 404 ], response.status
  end

  test "déplacer l'outil To-dos vers un autre projet" do
    cible = Project.create!(hub: @hub, name: "Cercle Jardin", kind: "circle", creator: @user)
    cible.project_memberships.create!(user: @user)
    post "/api/v1/todosets/#{@todoset.id}/move", params: { target_project_id: cible.id }, headers: @auth, as: :json
    assert_response :success
    assert_equal cible.id, @list.reload.bucket_id
  end

  test "déplacer l'outil vers un projet d'un autre hub : 404" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Fora", kind: "circle", creator: @user)
    post "/api/v1/todosets/#{@todoset.id}/move", params: { target_project_id: ailleurs.id }, headers: @auth, as: :json
    assert_response :not_found
    assert_equal @project.id, @list.reload.bucket_id
  end

  test "lister les modèles et en déposer un" do
    template = @hub.todolist_templates.create!(name: "Rentrée", creator: @user)
    get "/api/v1/todolist_templates", headers: @auth, as: :json
    assert_includes json["todolist_templates"].map { |t| t["id"] }, template.id

    assert_difference -> { @todoset.children.where(recordable_type: "Todolist").count }, 1 do
      post "/api/v1/todosets/#{@todoset.id}/template_copies", params: { template_id: template.id },
                                                              headers: @auth, as: :json
    end
    assert_response :created
  end

  test "déposer un modèle d'un autre hub : 404" do
    autre = hubs(:catalunya).todolist_templates.create!(name: "Ailleurs", creator: @user)
    post "/api/v1/todosets/#{@todoset.id}/template_copies", params: { template_id: autre.id }, headers: @auth, as: :json
    assert_response :not_found
  end

  test "mise à jour de la colline : positions et instantané" do
    @list.recordable.track_on_hill!(@todoset)
    assert_difference -> { @todoset.children.where(recordable_type: "HillChartSnapshot").count }, 1 do
      post "/api/v1/todosets/#{@todoset.id}/hill_chart_updates",
           params: { positions: { @list.id.to_s => 70 }, notify: "none" }, headers: @auth, as: :json
    end
    assert_response :created
    assert_equal 70, @list.reload.recordable.hill_position
  end

  test "mise à jour de la colline en lecture seule : refusée" do
    post "/api/v1/todosets/#{@todoset.id}/hill_chart_updates", params: { notify: "none" }, headers: @auth_autre, as: :json
    assert_includes [ 403, 404 ], response.status
  end

  # ── Check-ins ───────────────────────────────────────────────────────────────

  test "poser une question, la corriger, y répondre, s'en retirer" do
    questionnaire = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
    post "/api/v1/questionnaires/#{questionnaire.id}/questions", params: { title: "Quoi de neuf ?", frequency: "daily" },
                                                                 headers: @auth, as: :json
    assert_response :created
    question = Recording.find(json.dig("recording", "id"))
    assert_equal "daily", question.recordable.frequency

    patch "/api/v1/questions/#{question.id}", params: { paused: true }, headers: @auth, as: :json
    assert question.reload.recordable.paused

    post "/api/v1/questions/#{question.id}/answers", params: { body: "Les semis lèvent" }, headers: @auth, as: :json
    assert_response :created
    assert_equal 1, question.children.where(recordable_type: "Answer").count

    post "/api/v1/questions/#{question.id}/checkin_optout", headers: @auth, as: :json
    assert CheckinOptout.exists?(question_recording: question, user: @user)
    delete "/api/v1/questions/#{question.id}/checkin_optout", headers: @auth, as: :json
    assert_not CheckinOptout.exists?(question_recording: question, user: @user)
  end

  test "répondre à un id qui n'est pas une question : 404" do
    post "/api/v1/questions/#{@message.id}/answers", params: { body: "x" }, headers: @auth, as: :json
    assert_response :not_found
  end

  # ── Dossiers de projets ─────────────────────────────────────────────────────

  test "dossiers : créer, lister, corriger, réordonner, supprimer" do
    post "/api/v1/folders", params: { name: "Cercles", color: "green", icon: " 🌿 " }, headers: @auth, as: :json
    assert_response :created
    folder = @hub.folders.find(json.dig("folder", "id"))
    assert_equal "🌿", folder.icon

    get "/api/v1/folders", headers: @auth, as: :json
    assert_includes json["folders"].map { |f| f["id"] }, folder.id

    patch "/api/v1/folders/#{folder.id}", params: { name: "Cercles vivants" }, headers: @auth, as: :json
    assert_equal "Cercles vivants", folder.reload.name

    patch "/api/v1/folders/reorder", params: { order: [ { id: folder.id, position: 4 } ] }, headers: @auth, as: :json
    assert_response :no_content
    assert_equal 4, folder.reload.position

    delete "/api/v1/folders/#{folder.id}", headers: @auth, as: :json
    assert_response :no_content
    assert_not Folder.exists?(folder.id)
  end

  test "le dossier d'un autre hub : 404" do
    ailleurs = hubs(:catalunya).folders.create!(name: "Fora")
    patch "/api/v1/folders/#{ailleurs.id}", params: { name: "Piraté" }, headers: @auth, as: :json
    assert_response :not_found
    assert_equal "Fora", ailleurs.reload.name
  end

  # ── En-tête de projet ───────────────────────────────────────────────────────

  test "poser l'aiguille de santé du projet" do
    assert_difference -> { @project.needle_updates.count }, 1 do
      post "/api/v1/projects/#{@project.id}/needle_updates", params: { status: "some_risk", note: "Sécheresse" },
                                                             headers: @auth, as: :json
    end
    assert_response :created
  end

  test "l'aiguille par un non-membre : 403" do
    assert_no_difference -> { NeedleUpdate.count } do
      post "/api/v1/projects/#{@project.id}/needle_updates", params: { status: "on_track" },
                                                             headers: @auth_autre, as: :json
    end
    assert_response :forbidden
  end

  test "partager puis retirer le projet de Nova (admin)" do
    post "/api/v1/projects/#{@project.id}/nova_sharing", headers: @auth, as: :json
    assert_response :created
    assert NovaSharingRule.exists?(project: @project)

    delete "/api/v1/projects/#{@project.id}/nova_sharing", headers: @auth, as: :json
    assert_response :success
    assert_not NovaSharingRule.exists?(project: @project)
  end

  test "partager vers Nova sans être admin : 403" do
    post "/api/v1/projects/#{@project.id}/nova_sharing", headers: @auth_autre, as: :json
    assert_response :forbidden
    assert_not NovaSharingRule.exists?(project: @project)
  end

  # ── Conception : calage ─────────────────────────────────────────────────────

  test "caler une scène par sa largeur" do
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    design = Project.create!(hub: @hub, name: "Jardin-forêt", kind: "design", creator: @user, access: "all_access")
    design.project_memberships.create!(user: @user)
    scene = Recording.compose!(bucket: design, creator: @user, recordable: Concept.new(width_m: 150, height_m: 84),
                               title: "Concept")
    Tool.create!(project: design, kind: "plan", root_recording: scene, position: 99)

    patch "/api/v1/concepts/#{scene.id}/calibration", params: { scene_width_m: 200 }, headers: @auth, as: :json
    assert_response :success
    assert_equal "rescaled", json["calibration"]
    assert_in_delta 200, scene.reload.recordable.width_m.to_f, 0.01
  end

  test "caler un id qui n'est pas une scène : 404" do
    patch "/api/v1/concepts/#{@message.id}/calibration", params: { scene_width_m: 10 }, headers: @auth, as: :json
    assert_response :not_found
  end

  # ── Réglages personnels ─────────────────────────────────────────────────────

  test "faire taire puis rendre la parole à quelqu'un" do
    post "/api/v1/mutes", params: { muted_id: @autre.id }, headers: @auth, as: :json
    assert_response :created
    assert @user.mutes.exists?(muted_id: @autre.id)

    delete "/api/v1/mutes/#{@autre.id}", headers: @auth, as: :json
    assert_response :success
    assert_not @user.mutes.exists?(muted_id: @autre.id)
  end

  test "se faire taire soi-même : 422" do
    post "/api/v1/mutes", params: { muted_id: @user.id }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_not @user.mutes.exists?(muted_id: @user.id)
  end

  test "#1447 — mettre un salon en sourdine puis le réactiver" do
    salon = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    post "/api/v1/channel_mutes", params: { kind: "campfire", id: salon.id }, headers: @auth, as: :json
    assert_response :created
    assert ChannelMute.muted?(@user, salon.recordable)

    delete "/api/v1/channel_mutes", params: { kind: "campfire", id: salon.id }, headers: @auth, as: :json
    assert_response :success
    assert_not ChannelMute.muted?(@user, salon.recordable)
  end

  test "#1447 — une conversation où l'on ne participe pas : 404" do
    conversation = @hub.ping_conversations.create!
    conversation.ping_participants.create!(user: @autre)
    post "/api/v1/channel_mutes", params: { kind: "ping", id: conversation.id }, headers: @auth, as: :json
    assert_response :not_found
    assert_equal 0, ChannelMute.count
  end

  test "activer puis couper les notifications de boosts" do
    post "/api/v1/my/boost_notifications", headers: @auth, as: :json
    assert_response :created
    assert @user.reload.boost_notifications?

    delete "/api/v1/my/boost_notifications", headers: @auth, as: :json
    assert_not @user.reload.boost_notifications?
  end

  test "mes notes : écrire puis relire" do
    put "/api/v1/my/notes", params: { body: "<div>Commander du BRF</div>" }, headers: @auth, as: :json
    assert_response :success
    assert_includes Note.pad_for(@user, @hub).body.to_plain_text, "BRF"

    get "/api/v1/my/notes", headers: @auth, as: :json
    assert_includes json.dig("note", "body"), "BRF"
  end

  test "mes notes en onglets : lister, puis écrire dans un onglet précis" do
    Note.pad_for(@user, @hub)
    second = Note.add_tab!(@user, @hub, title: "Pépinière")

    put "/api/v1/my/notes", params: { id: second.id, body: "<div>Bouturer le sureau</div>" }, headers: @auth, as: :json
    assert_response :success
    assert_includes second.reload.body.to_plain_text, "sureau"

    get "/api/v1/my/notes", headers: @auth, as: :json
    assert_equal [ "Mes notes", "Pépinière" ], json["tabs"].map { |t| t["title"] }
    assert_includes json["tabs"].last["body"], "sureau"
  end

  test "mes notes sans jeton : 401" do
    get "/api/v1/my/notes", as: :json
    assert_response :unauthorized
  end
end
