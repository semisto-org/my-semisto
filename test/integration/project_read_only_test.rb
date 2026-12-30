require "test_helper"

# ── #1170 (ISC-1071/1072) — LE BANC LE PLUS IMPORTANT DE L'ISSUE ──────────────
#
# Ouvrir tous les projets en lecture est une ouverture en ÉCRITURE pour qui sait
# forger une requête, tant que la garde n'est pas au modèle. Ce banc tient la
# frontière, geste par geste : chaque action génératrice de données doit répondre
# 403 à un lecteur non membre — par l'ÉCRAN comme par l'API — et le bookmark,
# lui, doit passer.
#
# Les 403 ne viennent PAS d'une vérification de contrôleur recopiée : ils
# remontent de `Project::ReadOnlyAccess`, levée par `ProjectWriteGuarded` sur la
# spine, les recordables et les annexes. C'est pour ça que la console et l'API
# butent dessus au même titre que le navigateur.
class ProjectReadOnlyTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @proprio = users(:one)   # admin du hub, membre du projet
    @lecteur = users(:two)   # membre du hub, PAS du projet
    Membership.find_or_create_by!(user: @lecteur, hub: @hub) { |m| m.role = "member" }

    @projet = Project.create!(hub: @hub, name: "Academy 2026-2027", kind: "circle",
                              creator: @proprio, access: "invite_only")
    @projet.project_memberships.find_or_create_by!(user: @proprio)

    @board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @proprio).root_recording
    @message = Recording.compose!(bucket: @projet, creator: @proprio, parent: @board,
                                  recordable: Message.new(body: "Compte rendu"), title: "Réunion du 9 septembre")
    @todoset = @projet.install_tool!(kind: "todoset", creator: @proprio).root_recording
    @todolist = Recording.compose!(bucket: @projet, creator: @proprio, parent: @todoset,
                                   recordable: Todolist.new, title: "Réunion Academy — 9 septembre")
    @todo = Recording.compose!(bucket: @projet, creator: @proprio, parent: @todolist,
                               recordable: Todo.new, title: "Écrire le programme")

    sign_in_as @lecteur
    post switch_hub_path(@hub)
  end

  # ── La LECTURE s'ouvre ──────────────────────────────────────────────────────

  test "un non-membre ouvre le projet, voit son contenu et le bandeau" do
    get project_path(@projet, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 1, "sans bandeau, la page se lit comme un projet amputé"
    assert_match @projet.name, response.body
  end

  test "un non-membre ouvre les écrans des OUTILS du projet, avec leur contenu réel" do
    get message_board_path(@board, ancienne: 1)
    assert_response :success
    assert_match "Réunion du 9 septembre", response.body, "« et toutes les données du projet » (Michael, 2026-09-09)"

    # La page d'un message est celle de l'app React (#293) : la v1 y redirige un lecteur comme un membre.
    get message_path(@message)
    assert_redirected_to "/app/projects/#{@projet.id}/messages/#{@message.id}"

    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    assert_match "Réunion Academy", response.body
  end

  test "AUCUNE affordance d'écriture n'est rendue sur la page du projet" do
    get project_path(@projet, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=add-tool-trigger]", 0, "pas de « Ajouter un outil »"
    assert_select "[data-testid=add-tool-modal]", 0
    assert_select "[data-testid=project-header-star] form", 0, "l'étoile CRÉE une adhésion"
    assert_select "[data-testid=project-settings-menu]", 0
  end

  # La page d'un message est celle de l'app React (#293), qui lit `writable` et `edit` : ni composeur, ni
  # boost, ni abonnement, ni geste (`Message.test.tsx`, projet en lecture seule) ; le signet, LUI, reste
  # (`api_gestes_de_l_element_test`, signet sur un projet qu'on ne fait que lire).
  test "ni sur la page d'un message : l'API dit `writable` faux et ne porte pas `edit`" do
    get "/api/v1/my/projects/#{@projet.id}/messages/#{@message.id}"
    assert_response :success
    page = JSON.parse(response.body)["project_message"]
    assert_equal false, page.dig("projet", "writable")
    assert_nil page["edit"]
  end

  test "le bandeau porte une porte de sortie : demander l'accès et l'annuaire" do
    get project_path(@projet, ancienne: 1)
    assert_select "[data-testid=project-request-access]", 1
    assert_select "[data-testid=project-readonly-directory]", 1
  end

  # ── L'ÉCRITURE est refusée, geste par geste, PAR L'ÉCRAN ────────────────────

  test "commenter est refusé" do
    assert_no_difference -> { Recording.where(recordable_type: "Comment").count } do
      post message_comments_path(@message), params: { comment: { body: "Je passe par là" } }
    end
    assert_response :forbidden
  end

  test "booster est refusé" do
    assert_no_difference -> { Boost.count } do
      post boosts_path, params: { recording_id: @message.id, boost: { content: "🙌" } }
    end
    assert_response :forbidden
  end

  test "s'abonner est refusé" do
    assert_no_difference -> { Subscription.count } do
      post subscriptions_path, params: { recording_id: @message.id }
    end
    assert_response :forbidden
  end

  test "cocher une to-do est refusé" do
    patch todo_path(@todo), params: { todo: { completed: "1" } }
    assert_response :forbidden
    assert_not @todo.recordable.reload.completed, "la coche est une écriture sur le projet"
  end

  test "mettre à la corbeille est refusé" do
    patch trash_recording_path(@message)
    assert_response :forbidden
    assert_equal "active", @message.reload.status
  end

  test "renommer le projet est refusé" do
    patch project_path(@projet), params: { project: { name: "Renommé par un passant" } }
    assert_response :not_found, "les portes d'ÉCRITURE du projet gardent la porte de l'appartenance"
    assert_equal "Academy 2026-2027", @projet.reload.name
  end

  # ── …et le BOOKMARK passe ──────────────────────────────────────────────────

  test "le bookmark est la seule écriture tolérée, et il passe" do
    assert_difference -> { Bookmark.count }, 1 do
      post bookmarks_path, params: { recording_id: @message.id }
    end
    assert_response :redirect
    assert @message.reload.bookmarked?(@lecteur)

    # …et il se retire aussi (la bascule est le même geste).
    assert_difference -> { Bookmark.count }, -1 do
      post bookmarks_path, params: { recording_id: @message.id }
    end
  end

  # ── La garde est AU MODÈLE : ni l'écran ni l'API ne la portent ──────────────

  test "la console elle-même bute : la garde vit au modèle, pas au contrôleur" do
    Current.user = @lecteur
    assert_raises(Project::ReadOnlyAccess) do
      Recording.compose!(bucket: @projet, creator: @lecteur, parent: @board,
                         recordable: Message.new(body: "forgé"), title: "Par la console")
    end
    assert_raises(Project::ReadOnlyAccess) { @message.boost!(booster: @lecteur, content: "🙌") }
  ensure
    Current.user = nil
  end

  test "un membre du projet, lui, écrit toujours — la garde ne gêne personne d'autre" do
    sign_in_as @proprio
    post switch_hub_path(@hub)
    assert_difference -> { Recording.where(recordable_type: "Comment").count }, 1 do
      post message_comments_path(@message), params: { comment: { body: "Bien noté" } }
    end
  end

  # ── PAR L'API ──────────────────────────────────────────────────────────────

  test "l'API rend 200 en lecture avec writable: false, et 403 read_only_project en écriture" do
    jeton = ApiToken.create!(user: @lecteur, hub: @hub, name: "banc", scopes: %w[projecto])
    entetes = { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }

    get "/api/v1/projects/#{@projet.id}", headers: entetes
    assert_response :success
    corps = JSON.parse(response.body)["project"]
    assert_equal false, corps["writable"], "il lit, il n'écrit pas — et l'API le DIT"
    assert_equal "invite_only", corps["access"]

    assert_no_difference -> { Recording.count } do
      post "/api/v1/recordings", params: { project_id: @projet.id, type: "Message", parent_id: @board.id, title: "forgé" },
           headers: entetes
    end
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
  end

  test "l'API liste tout le hub avec scope=hub, et rien de plus par défaut" do
    jeton = ApiToken.create!(user: @lecteur, hub: @hub, name: "banc", scopes: %w[projecto])
    entetes = { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }

    get "/api/v1/projects", headers: entetes
    assert_response :success
    ids = JSON.parse(response.body)["projects"].map { |p| p["id"] }
    assert_not_includes ids, @projet.id, "scope=member (défaut) = le comportement d'avant, mot pour mot"

    get "/api/v1/projects", params: { scope: "hub" }, headers: entetes
    assert_response :success
    assert_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, @projet.id

    get "/api/v1/projects", params: { scope: "galaxie" }, headers: entetes
    assert_response :unprocessable_content
    assert_equal "scope_unknown", JSON.parse(response.body).dig("error", "code")
  end

  test "l'isolation inter-hubs tient : un projet d'un autre hub reste un 404" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Horta", kind: "circle",
                               creator: @proprio, access: "all_access")
    get project_path(ailleurs, ancienne: 1)
    assert_response :not_found
  end
end
