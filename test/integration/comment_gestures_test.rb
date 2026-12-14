require "test_helper"

# #739 — les GESTES d'un commentaire de la spine. Un commentaire se rendait nu :
# avatar, nom, date, corps, et rien d'autre, sur les douze écrans qui portent un
# fil. Aucune route `comments#update` n'existait — un commentaire publié avec une
# faute restait faux pour toujours.
#
# Toute la mécanique était pourtant là, parce qu'un commentaire EST un Recording :
# bookmarks (ISC-405), `boost!`, corbeille. Ce qui manquait
# était l'UI par commentaire et la route d'édition.
class CommentGesturesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @autre)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                              recordable: Todolist.new, title: "Semis")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                               recordable: Todo.new, title: "Trier les graines")
    @comment = @todo.comment!(creator: @user, body: "<div>Première version</div>")
    @comment_autre = @todo.comment!(creator: @autre, body: "<div>Pas la mienne</div>")
  end

  # ── Édition ────────────────────────────────────────────────────────────
  test "l'auteur corrige son commentaire" do
    patch comment_path(@comment), params: { comment: { body: "<div>Version corrigée</div>" } }
    assert_redirected_to todo_path(@todo, anchor: "comment_#{@comment.id}")
    assert_includes @comment.reload.recordable.body.to_s, "Version corrigée"
  end

  test "un NON-auteur ne peut pas corriger — 403, et le corps ne bouge pas" do
    patch comment_path(@comment_autre), params: { comment: { body: "<div>Détournement</div>" } }
    assert_response :forbidden
    assert_includes @comment_autre.reload.recordable.body.to_s, "Pas la mienne"
  end

  test "un commentaire d'un autre HUB n'est pas trouvé" do
    autre_hub = hubs(:catalunya)
    pau = User.create!(email_address: "pau-comm@example.cat", password: "password", full_name: "Pau")
    Membership.create!(user: pau, hub: autre_hub, role: "member")
    projet_cat = Project.create!(hub: autre_hub, name: "Cat", kind: "circle", creator: pau)
    set_cat = projet_cat.install_tool!(kind: "todoset", name: "Feina", creator: pau).root_recording
    liste_cat = Recording.compose!(bucket: projet_cat, creator: pau, parent: set_cat,
                                   recordable: Todolist.new, title: "Llista")
    comm_cat = liste_cat.comment!(creator: pau, body: "<div>Fora</div>")
    patch comment_path(comm_cat), params: { comment: { body: "<div>Nope</div>" } }
    assert_response :not_found
  end

  test "l'édition RESYNCHRONISE les mentions : une citation ajoutée cite, une citation retirée ne cite plus" do
    # Au départ, aucune mention.
    assert_empty @comment.mentions.reload

    # Une correction qui AJOUTE une citation : mention créée, abonnement posé.
    patch comment_path(@comment), params: { comment: { body: "<div>Merci @#{@autre.display_name}</div>" } }
    assert_redirected_to todo_path(@todo, anchor: "comment_#{@comment.id}")
    assert_equal [ @autre.id ], @comment.mentions.reload.pluck(:mentioned_user_id)
    assert_includes @todo.subscriptions.map(&:user), @autre

    # Une correction qui la RETIRE : la mention disparaît — le corps est la
    # source de vérité, une édition doit pouvoir défaire une citation.
    patch comment_path(@comment), params: { comment: { body: "<div>Merci tout le monde</div>" } }
    assert_empty @comment.mentions.reload
  end

  test "l'auteur ne se cite jamais lui-même" do
    patch comment_path(@comment), params: { comment: { body: "<div>note pour @#{@user.display_name}</div>" } }
    assert_empty @comment.mentions.reload
  end

  # ── La ligne « prévenus » ──────────────────────────────────────────────
  test "prévenus : les cités du commentaire et les abonnés du porteur, jamais l'auteur" do
    solo = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                              recordable: Todo.new, title: "Sans abonné")
    commentaire = solo.comment!(creator: @user, body: "<div>Seul</div>")
    # `comment!` abonne son auteur — et l'auteur ne se prévient pas lui-même.
    assert_empty commentaire.comment_notified_users

    cite = solo.comment!(creator: @user, body: "<div>Coucou</div>", mentioned: [ @autre ])
    assert_equal [ @autre ], cite.comment_notified_users
  end

  # ── Corbeille ──────────────────────────────────────────────────────────
  test "l'auteur envoie son commentaire à la corbeille" do
    patch trash_recording_path(@comment)
    assert_equal "trashed", @comment.reload.status
  end

  # ── Boost ──────────────────────────────────────────────────────────────
  test "un boost se pose sur un commentaire puis se retire — et seulement le sien" do
    post boosts_path(recording_id: @comment.id, content: "🎉")
    boost = @comment.boosts.reload.sole
    assert_equal "🎉", boost.content
    assert_equal @user, boost.booster

    # Le boost d'un autre ne se retire pas.
    autre_boost = @comment.boost!(booster: @autre, content: "👏")
    delete boost_path(autre_boost)
    assert_response :forbidden
    assert Boost.exists?(autre_boost.id)

    # Le sien, si.
    delete boost_path(boost)
    assert_not Boost.exists?(boost.id)
  end

  # ── Contrat DOM, sur les DEUX fils ─────────────────────────────────────
  test "fil de la spine (page de tâche) : la ligne porte ancre, menu, grille, gestes" do
    get todo_path(@todo, ancienne: 1)
    assert_response :success
    assert_select "div##{"comment_#{@comment.id}"}[data-testid=comment]"
    assert_select "button[data-testid=comment-menu]", count: 2 # le ··· est sur TOUTES les lignes
    # La grille de réaction vient de Boost::QUICK_MENU, pas d'un emoji en dur.
    assert_select "[data-testid=comment-boost-emoji]", count: Boost::QUICK_MENU.size * 2
    assert_select "[data-testid=comment-bookmark]"
    assert_select "[data-testid=comment-bubble-preset]", 0 # « Remonter » supprimé (2026-11-16)
    assert_select "[data-testid=comment-copy-link]"
    assert_select "[data-testid=comment-notified]"
    # « Modifier » et « Corbeille » ne sortent que sur SA ligne : le menu ne
    # propose jamais un geste qui finirait en 403.
    assert_select "form[data-testid=comment-edit-form]", count: 1
    assert_select "form[data-testid=comment-trash-form]", count: 1
  end

  test "fil des annotations (page de message) : la MÊME ligne, sans plus de 🙌 en dur" do
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    session = session_academy!(hub: @hub, user: @user)
    board = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: session, creator: @user, parent: board,
                                 recordable: Message.new, title: "Bonjour")
    c = message.comment!(creator: @user, body: "<div>Salut</div>")
    get message_path(message)
    assert_response :success
    assert_select "div##{"comment_#{c.id}"}[data-testid=comment]"
    assert_select "button[data-testid=comment-menu]"
    assert_select "[data-testid=comment-boost-emoji]", count: Boost::QUICK_MENU.size
    assert_select "form[data-testid=comment-edit-form]"
  end

  test "la confirmation de corbeille annonce sa destination" do
    get todo_path(@todo, ancienne: 1)
    assert_response :success
    confirm = css_select("form[data-testid=comment-trash-form]").first["data-turbo-confirm"]
    assert_equal I18n.t("ui.corbeille_confirm_defaut"), confirm
    assert_match(/corbeille/i, confirm)
  end

  test "les chips de boost portent l'avatar du booster et le retrait du sien" do
    @comment.boost!(booster: @user, content: "🎉")
    @comment.boost!(booster: @autre, content: "👏")
    get todo_path(@todo, ancienne: 1)
    assert_select "[data-testid=comment-boost-chip]", count: 2
    # Un seul retrait : le sien.
    assert_select "[data-testid=comment-boost-remove]", count: 1
  end
  # ── #782 — le geste se VOIT, et ne quitte pas la page ──────────────────

  # Depuis Turbo (le cas normal), la ligne disparaît en place : la réponse est un
  # retrait sur l'ancre du commentaire, et rien d'autre. Aucune navigation.
  test "mettre un commentaire à la corbeille retire la ligne EN PLACE, sans navigation" do
    patch trash_recording_path(@comment), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_match(/action="remove"/, response.body)
    assert_match(/target="comment_#{@comment.id}"/, response.body)
    assert_equal "trashed", @comment.reload.status
  end

  # Sans Turbo, on revient sur la page du PORTEUR — jamais sur celle du projet,
  # qui faisait perdre la tâche ou le message qu'on était en train de lire.
  test "sans Turbo, le geste revient sur la page du porteur — jamais sur le projet" do
    patch trash_recording_path(@comment)
    assert_redirected_to todo_path(@todo, anchor: "comment_#{@comment.id}")
    refute_equal project_path(@project), response.location
  end

  test "le retour vise le porteur quelle que soit sa famille (message, document)" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Bonjour")
    sur_message = message.comment!(creator: @user, body: "<div>Sur le message</div>")
    patch trash_recording_path(sur_message)
    assert_redirected_to message_path(message, anchor: "comment_#{sur_message.id}")

    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                             recordable: Document.new, title: "Note")
    sur_doc = doc.comment!(creator: @user, body: "<div>Sur le doc</div>")
    patch trash_recording_path(sur_doc)
    assert_redirected_to document_path(doc, anchor: "comment_#{sur_doc.id}")
  end

  test "après le geste, la page du porteur ne rend plus le corps du commentaire" do
    patch trash_recording_path(@comment)
    get todo_path(@todo, ancienne: 1)
    assert_response :success
    assert_select "div##{"comment_#{@comment.id}"}", count: 0
    assert_no_match(/Première version/, response.body)
  end

  # La garde vivait UNIQUEMENT dans la vue : le ··· ne proposait le geste qu'à
  # l'auteur, mais un PATCH direct passait pour n'importe quel membre qui voyait
  # le fil. Trou trouvé en écrivant ce test, et fermé — le contrôleur lit le
  # MÊME prédicat que l'UI.
  test "le geste est gardé côté SERVEUR : on ne jette pas le commentaire d'un autre" do
    patch trash_recording_path(@comment_autre)
    assert_response :forbidden
    assert_equal "active", @comment_autre.reload.status
  end

  test "la garde tient aussi depuis Turbo, pas seulement en HTML nu" do
    patch trash_recording_path(@comment_autre), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :forbidden
    assert_equal "active", @comment_autre.reload.status
  end

  # Dans la corbeille du projet, un commentaire se lisait « Comment · Comment ».
  test "la corbeille du projet nomme le commentaire par son extrait et son porteur" do
    @comment.trash!
    get "/api/v1/my/projects/#{@project.id}/trash"
    assert_response :success
    ligne = JSON.parse(response.body)["project_trash"]["elements"].sole
    assert_match(/Première version/, ligne["title"])
    assert_match(/Commentaire sur/, ligne["kind"])
    assert_no_match(/\AComment\z/, ligne["kind"])
  end

  test "restaurer depuis la corbeille remet le commentaire dans le fil" do
    @comment.trash!
    patch restore_recording_path(@comment)
    assert_equal "active", @comment.reload.status
    get todo_path(@todo, ancienne: 1)
    assert_select "div##{"comment_#{@comment.id}"}", count: 1
  end
end
