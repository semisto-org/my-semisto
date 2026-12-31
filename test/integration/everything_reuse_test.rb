require "test_helper"

# #891 — « La totale » rend ses éléments avec LES PARTIALS DE LEURS OUTILS.
#
# Le test qui porte cette issue n'est pas visuel : il vérifie la RÉUTILISATION.
# On rend le même élément dans son outil et dans sa vue agrégée, et on compare
# les marqueurs structurels. S'ils divergent, c'est qu'une présentation
# parallèle subsiste — et c'est exactement le défaut que Michael constate.
class EverythingReuseTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @user.update!(full_name: "Michael Brasseur")
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)

    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                  recordable: Message.new(body: "Le point de la semaine"),
                                  title: "Point météo de la semaine")

    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
    @task = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: Todo.new(due_on: Date.current + 3), title: "Tailler les pommiers")
    TodoAssignment.create!(todo: @task.recordable, user: @user, assigner: @user)

    @vault = @project.install_tool!(kind: "vault", name: "Coffre", creator: @user).root_recording
    @doc = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                              recordable: Document.new, title: "Compte-rendu de chantier")

    @comment = Recording.compose!(bucket: @project, creator: @user, parent: @message,
                                      recordable: Comment.new(body: "Bien noté"), title: "Comment")
  end

  # Les marqueurs de présentation d'un élément, tels qu'ils sont RENDUS.
  def landmarks(body, around)
    fragment = body[/#{Regexp.escape(around)}.{0,2500}/m].to_s
    fragment.scan(/data-testid="([a-z0-9-]+)"/).flatten.uniq
  end

  # ── LE TEST CENTRAL : même élément, mêmes marqueurs des deux côtés ─────────

  test "un MESSAGE est rendu par le partial du tableau de messages" do
    get message_board_path(@board, ancienne: 1)
    tool = response.body
    get everything_messages_path(ancienne: 1)
    aggregated = response.body

    # Le tableau et l'agrégat rendent la MÊME ligne : les marqueurs propres à la
    # ligne de message s'y trouvent des deux côtés.
    %w[mb-message-title mb-message-byline].each do |landmark|
      assert_match(/data-testid="#{landmark}"/, tool, "outil : #{landmark}")
      assert_match(/data-testid="#{landmark}"/, aggregated, "agrégat : #{landmark} — présentation parallèle ?")
    end
    assert_match(/Point météo de la semaine/, aggregated)
  end

  test "une TÂCHE porte les mêmes badges que dans sa liste" do
    get todoset_path(@todoset, ancienne: 1)
    tool = response.body
    get everything_tasks_path(ancienne: 1)
    aggregated = response.body

    # Assigné et échéance : le traitement des avatars et des dates est le même.
    %w[todo-line-assignee todo-line-due].each do |landmark|
      assert_match(/data-testid="#{landmark}"/, tool, "outil : #{landmark}")
      assert_match(/data-testid="#{landmark}"/, aggregated, "agrégat : #{landmark} — présentation parallèle ?")
    end
  end

  test "un FICHIER est rendu par la carte du coffre" do
    get vault_path(@vault, ancienne: 1)
    assert_match(/data-testid="vault-item"/, response.body, "outil")

    get everything_files_path(ancienne: 1)
    assert_match(/data-testid="vault-item"/, response.body, "agrégat : la carte du coffre, réutilisée")
    # …mais SANS la case de lot : elle est reliée à `form#vault-bulk`, absent ici.
    assert_no_match(/data-testid="vault-select-box"/, response.body,
                    "une case reliée à un formulaire absent serait un contrôle mort")
  end

  test "un COMMENTAIRE est rendu par la ligne de commentaire de la spine" do
    # La page d'un message est celle de l'app React (#293) : le fil v1 se lit sur la page d'une tâche,
    # qui rend la même ligne de commentaire.
    Recording.compose!(bucket: @project, creator: @user, parent: @task,
                       recordable: Comment.new(body: "À tailler en février"), title: "Comment")
    get todo_path(@task, ancienne: 1)
    assert_match(/data-testid="comment"/, response.body, "outil")

    get everything_comments_path(ancienne: 1)
    assert_match(/data-testid="comment"/, response.body, "agrégat : la ligne de la spine, réutilisée")
  end

  # ── Les quatre vues, et ce qu'elles ajoutent ──────────────────────────────

  test "les QUATRE vues rendent leur famille, et disent d'où vient chaque élément" do
    { everything_messages_path(ancienne: 1) => "Point météo de la semaine",
      everything_tasks_path(ancienne: 1) => "Tailler les pommiers",
      everything_files_path(ancienne: 1) => "Compte-rendu de chantier",
      everything_comments_path(ancienne: 1) => "Bien noté" }.each do |path, expected|
      get path
      assert_response :success, path
      assert_match(/#{Regexp.escape(expected)}/, response.body, path)
      # La PROVENANCE : le projet, écrit sous chaque élément. C'est la seule
      # chose qu'un agrégat ajoute à ce que l'outil montre — et sans elle, deux
      # tâches homonymes de deux listes seraient indiscernables (E4, ISC-46).
      assert_select "[data-testid=everything-bucket]", { minimum: 1 }, path.to_s
    end
  end

  test "un lien mène à L'ÉLÉMENT, pas à un écran générique" do
    # On vise LA destination profonde de chaque type, celle que la table de
    # deep-links produit — pas « une URL quelconque ». `todo_path` et
    # `message_path` sont exactement ce que rend `everything_item_path` pour ces
    # deux types ; les nommer ici rend le test lisible sans le rendre faux.
    get everything_tasks_path(ancienne: 1)
    assert_select "a[href=?]", todo_path(@task), minimum: 1

    get everything_messages_path(ancienne: 1)
    assert_select "a[href=?]", message_path(@message), minimum: 1
  end

  # ── Les rattachements de #772 sont conservés ──────────────────────────────

  test "les rattachements de #772 tiennent : InboxForward aux messages, Answer aux commentaires" do
    assert_equal %w[Message InboxForward], EverythingController::SCREENS.to_h.fetch("messages")
    assert_equal %w[Comment Answer], EverythingController::SCREENS.to_h.fetch("comments")
  end

  # ── L'ACCÈS, le défaut le plus coûteux qu'une refonte d'affichage puisse
  #    introduire ─────────────────────────────────────────────────────────────

  test "un projet qu'on ne voit pas ne fuit dans AUCUNE des quatre vues" do
    private = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @user, access: "invite_only")
    private.project_memberships.where.not(user: User.nova).destroy_all
    board = private.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: private, creator: @user, parent: board,
                       recordable: Message.new, title: "SECRET DE POLICHINELLE")

    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    Membership.find_by(user: other, hub: @hub).update_column(:role, "member")
    sign_in_as other
    post switch_hub_path(@hub)

    [ everything_messages_path(ancienne: 1), everything_files_path(ancienne: 1),
      everything_tasks_path(ancienne: 1), everything_comments_path(ancienne: 1) ].each do |path|
      get path
      assert_response :success, path
      assert_no_match(/SECRET DE POLICHINELLE/, response.body, "fuite sur #{path}")
    end
  end
end
