require "test_helper"

# Clore les commentaires (loop autonome it. 6) — le dernier morceau nommé
# d'ISC-160 : « fonctionnalité à écrire, pas branchement oublié ». Une
# discussion qui a abouti se FERME — plus personne n'ajoute, le fil reste
# lisible — et se rouvre au besoin. La règle vit au MODÈLE (validation à la
# naissance d'un Comment) : l'écran, un POST forgé et la spine API tombent
# dessus pareil — l'invariant spine, encore.
class CommentsClosingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @autre ].each { |u| @project.project_memberships.create!(user: u) }
    @board = @project.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                  recordable: Message.new(body: "<div>Point météo</div>"), title: "Point météo")
  end

  # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293) ; le fil
  # v1 se mesure sur la page d'un message de session.
  def message_servi_en_v1
    session = session_academy!(hub: @hub, user: @user)
    session.project_memberships.find_or_create_by!(user: @autre)
    tableau = session.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
    Recording.compose!(bucket: session, creator: @user, parent: tableau,
                       recordable: Message.new(body: "<div>Point météo</div>"), title: "Point météo")
  end

  # ── La règle, au modèle ─────────────────────────────────────────────────────

  test "clore ferme la porte à la NAISSANCE d'un commentaire — comment!, POST forgé et API pareil" do
    @message.close_comments!(by: @user)
    assert @message.reload.comments_closed?

    assert_raises(ActiveRecord::RecordInvalid) do
      @message.comment!(creator: @autre, body: "Trop tard ?")
    end

    post message_comments_path(@message), params: { comment: { body: "Par le web" } }
    assert_response :see_other, "la naissance refusée redirige avec l'alerte"
    assert_equal 0, @message.comments.count

    token = ApiToken.create!(user: @autre, hub: @hub, name: "test", scopes: %w[projecto])
    post "/api/v1/recordings", headers: { "Authorization" => "Bearer #{token.raw_token}" },
                               params: { type: "Comment", project_id: @project.id, parent_id: @message.id, body: "Par la spine" }
    assert_response :unprocessable_entity
    assert_equal 0, @message.comments.count
  end

  test "rouvrir rend la parole — et le journal raconte les deux gestes" do
    @message.close_comments!(by: @user)
    @message.reopen_comments!(by: @autre)
    assert_not @message.reload.comments_closed?
    assert_nothing_raised { @message.comment!(creator: @autre, body: "On reprend.") }

    actions = @message.events.order(:created_at).pluck(:action)
    assert_includes actions, "comments_closed"
    assert_includes actions, "comments_reopened"
  end

  test "un fil clos reste LISIBLE — clore n'est pas effacer" do
    message = message_servi_en_v1
    message.comment!(creator: @autre, body: "Vu, merci !")
    message.close_comments!(by: @user)
    get message_path(message)
    assert_response :success
    assert_includes response.body, "Vu, merci !"
  end

  # ── L'écran ─────────────────────────────────────────────────────────────────

  test "fil clos : le composeur disparaît, l'avis le remplace — message ET page tâche" do
    message = message_servi_en_v1
    message.close_comments!(by: @user)
    get message_path(message)
    assert_select "[data-testid=comment-form]", 0, "un composeur sur un fil clos est un bouton qui ment"
    assert_includes response.body, I18n.t("ui.commentaires_clos")

    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")
    tache = Recording.compose!(bucket: @project, creator: @user, parent: liste, recordable: Todo.new, title: "Clôture")
    tache.close_comments!(by: @user)
    get todo_path(tache, ancienne: 1)
    assert_select "[data-testid=recording-comments] form", 0
    assert_includes response.body, I18n.t("ui.commentaires_clos")
  end

  test "le ··· porte le geste, et il BASCULE — Clore puis Rouvrir" do
    message = message_servi_en_v1
    get message_path(message)
    assert_select "form[action='#{close_comments_recording_path(message)}']", 1
    assert_select "form[action='#{reopen_comments_recording_path(message)}']", 0

    message.close_comments!(by: @user)
    get message_path(message)
    assert_select "form[action='#{reopen_comments_recording_path(message)}']", 1
    assert_select "form[action='#{close_comments_recording_path(message)}']", 0
  end

  test "les routes web basculent l'état, dans le hub seulement" do
    patch close_comments_recording_path(@message)
    assert @message.reload.comments_closed?
    patch reopen_comments_recording_path(@message)
    assert_not @message.reload.comments_closed?
  end
end
