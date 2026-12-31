require "test_helper"

# #600 — « Quand c'est fait → prévenir ces personnes ».
#
# Relevé chez eux : la deuxième rangée du formulaire « Add a to-do » est
# « When done », placeholder « Notify these people… ». #598 l'avait écarté
# faute de moteur derrière ; ce fichier est la preuve que le moteur existe.
#
# Trois comptes, comme `subtask_notifications_test` : l'ACTEUR de la
# complétion (qui ne doit jamais s'auto-prévenir), un GUETTEUR posé sur la
# tâche, et un utilisateur HORS PROJET (qui ne doit pas pouvoir y être posé,
# sinon on lui promet une notification vers un écran qu'il ne peut pas ouvrir).
class TodoCompletionWatchersTest < ActionDispatch::IntegrationTest
  setup do
    @actor = users(:one)
    @watcher = users(:two)
    @outside = User.create!(email_address: "dehors-600@terranova.test", full_name: "Dora Dehors",
                           kind: "human", password: "password")
    @hub = hubs(:wallonie)
    sign_in_as @actor
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @actor)
    [ @actor, @watcher ].each { |u| @project.project_memberships.create!(user: u) }
    Membership.find_or_create_by!(user: @watcher, hub: @hub) { |m| m.role = "member" }
    Membership.find_or_create_by!(user: @outside, hub: @hub) { |m| m.role = "member" }

    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @actor).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @actor, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
  end

  def notifications_for(user) = Notification.where(recipient: user, kind: "todo_completed")

  def compose_todo(title: "Réparer la clôture", watchers: [])
    recording = Recording.compose!(bucket: @project, creator: @actor, parent: @selected_list,
                                   recordable: Todo.new, title: title)
    recording.recordable.completion_watcher_ids = watchers.map(&:id)
    recording
  end

  # ── Le moteur ──────────────────────────────────────────────────────────────

  test "l'achèvement prévient les guetteurs, jamais l'acteur du geste" do
    todo = compose_todo(watchers: [ @watcher, @actor ])

    assert_difference -> { notifications_for(@watcher).count }, 1 do
      assert_no_difference -> { notifications_for(@actor).count } do
        todo.recordable.complete!(by: @actor)
      end
    end
    notification = notifications_for(@watcher).last
    assert_equal @actor, notification.actor
    assert_equal todo, notification.recording, "la notification pointe LA TÂCHE achevée"
  end

  test "une tâche sans guetteur ne notifie personne" do
    todo = compose_todo
    assert_no_difference -> { Notification.where(kind: "todo_completed").count } do
      todo.recordable.complete!(by: @actor)
    end
  end

  # Décision Michael du 2026-08-04 : la notification dit un ÉVÉNEMENT RÉEL.
  # Re-cocher après réouverture, c'est un second achèvement — on re-prévient.
  test "rouvrir puis re-cocher prévient une seconde fois ; rouvrir ne notifie rien" do
    todo = compose_todo(watchers: [ @watcher ])
    todo.recordable.complete!(by: @actor)

    assert_no_difference -> { notifications_for(@watcher).count } do
      todo.recordable.reopen!
    end
    assert_difference -> { notifications_for(@watcher).count }, 1 do
      todo.recordable.complete!(by: @actor)
    end
    assert_equal 2, notifications_for(@watcher).count
  end

  # Doctrine calme (ISC-44) : on CONSOMME `Recording#notify!`, on ne le contourne
  # pas — mutes, Shhh et préférences #108/#132 s'appliquent sans code en plus.
  test "le moteur calme est respecté : silence total, mute et portée restreinte" do
    todo = compose_todo(watchers: [ @watcher ])
    # `reload` avant chaque salve : la tâche est relue à chaque requête en vrai,
    # et on veut lire les préférences du guetteur telles qu'elles sont EN BASE.
    finished = -> { todo.recordable.reload.tap(&:reopen!).complete!(by: @actor) }

    # #794 — « Chut… » diffère : la notification naît et attend la levée. Les deux
    # gardes suivantes, elles, suppriment bel et bien (portée restreinte, kind mute).
    @watcher.silence_notifications!
    assert_difference -> { notifications_for(@watcher).count }, 1, &finished

    @watcher.unsilence_notifications!
    @watcher.update!(notification_scope: "mentions_only")
    assert_no_difference -> { notifications_for(@watcher).count }, &finished

    @watcher.update!(notification_scope: "all", muted_notification_kinds: [ "todo_completed" ])
    assert_no_difference -> { notifications_for(@watcher).count }, &finished

    # Et le témoin : préférences rendues, la notification repart.
    @watcher.update!(muted_notification_kinds: [])
    assert_difference -> { notifications_for(@watcher).count }, 1, &finished
  end

  test "le kind todo_completed porte un libellé français" do
    assert_equal "a terminé la tâche", I18n.t("notifications.kinds.todo_completed")
    assert_equal I18n.t("notifications.kinds.todo_completed"), I18n.t("ui.notif_todo_completed")
  end

  # ── Bornage aux membres du projet ──────────────────────────────────────────

  test "une personne hors du projet ne peut pas être posée en guetteuse" do
    todo = compose_todo(watchers: [ @watcher, @outside ])
    assert_equal [ @watcher.id ], todo.recordable.reload.completion_watcher_ids,
      "le bornage vit au MODÈLE : un POST forgé et l'API tombent sur la même règle"

    assert_no_difference -> { notifications_for(@outside).count } do
      todo.recordable.complete!(by: @actor)
    end
  end

  # ── L'écran : formulaire de création ───────────────────────────────────────

  test "le formulaire de création porte la rangée « Quand c'est fait » en DEUXIÈME position" do
    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    assert_response :success

    form = css_select("[data-testid=todo-add-form]").first
    assert_equal 1, form.css("[data-testid=todo-add-watchers]").size

    labels = form.css("[data-testid=todo-field-row] dt").map { |dt| dt.text.strip }
    assert_equal I18n.t("ui.assignee_a"), labels.first
    assert_equal I18n.t("ui.quand_c_est_fait"), labels.second,
      "ordre relevé chez eux (VISUAL-SPEC §17 et §21) : assignés, quand c'est fait, échéance…"

    # Bornage à l'écran : seuls les membres du projet sont proposés. ISC-894 — la
    # rangée est passée au sélecteur de personnes partagé : les candidats vivent
    # dans son `<select>` de secours (la voie sans JavaScript) et dans son
    # catalogue `<template>`. On lit le secours, qui est la soumission par défaut.
    names = form.css("[data-testid=todo-add-watcher-fallback] option").map { |o| o.text.strip }
    assert_includes names, @watcher.display_name
    assert_not_includes names, @outside.display_name
  end

  test "la création POSE les guetteurs" do
    post todolist_todos_path(@selected_list), params: {
      todo: { title: "Commander le grillage", completion_watcher_ids: [ "", @watcher.id.to_s ] }
    }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last
    assert_equal [ @watcher.id ], todo.recordable.completion_watcher_ids
  end

  # ── L'écran : page tâche ───────────────────────────────────────────────────

  test "la page tâche rend la rangée et permet de CORRIGER les guetteurs" do
    todo = compose_todo(watchers: [ @watcher ])

    get todo_path(todo, ancienne: 1)
    assert_response :success
    assert_equal 1, css_select("[data-testid=todo-watchers-row]").size
    labels = css_select("[data-testid=todo-field-row] dt").map { |dt| dt.text.strip }
    assert_equal I18n.t("ui.assignee_a"), labels.first
    assert_equal I18n.t("ui.quand_c_est_fait"), labels.second

    patch todo_path(todo), params: { todo: { completion_watcher_ids: [ "" ] } }
    assert_empty todo.recordable.reload.completion_watcher_ids,
      "sans champ caché vide, on ne pourrait plus JAMAIS retirer un guetteur"

    patch todo_path(todo), params: { todo: { completion_watcher_ids: [ "", @watcher.id.to_s ] } }
    assert_equal [ @watcher.id ], todo.recordable.reload.completion_watcher_ids
  end

  # ── La spine API ───────────────────────────────────────────────────────────

  test "l'API pose, sérialise et remplace les guetteurs" do
    token = ApiToken.create!(user: @actor, hub: @hub, name: "test", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    post "/api/v1/recordings", headers: auth, params: {
      type: "Todo", project_id: @project.id, parent_id: @selected_list.id, title: "Par la spine",
      completion_watcher_ids: [ @watcher.id ]
    }
    assert_response :created
    id = JSON.parse(response.body).dig("recording", "id")
    todo = Recording.find(id)
    assert_equal [ @watcher.id ], todo.recordable.completion_watcher_ids

    get "/api/v1/recordings/#{id}", headers: auth
    assert_equal [ @watcher.id ], JSON.parse(response.body).dig("recording", "todo", "completion_watcher_ids")

    patch "/api/v1/recordings/#{id}", headers: auth, params: { completion_watcher_ids: [] }
    assert_response :success
    assert_empty todo.recordable.reload.completion_watcher_ids

    # Le bornage tient aussi par la spine — même entonnoir que l'écran.
    patch "/api/v1/recordings/#{id}", headers: auth, params: { completion_watcher_ids: [ @outside.id ] }
    assert_response :success
    assert_empty todo.recordable.reload.completion_watcher_ids
  end
end
