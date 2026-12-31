require "test_helper"

# L'assignation NOTIFIE (ISC-44, it. 7 loop) — être assigné est un canal
# dirigé : immédiat, comme la mention et le ping. Le trou : seules les
# SOUS-tâches notifiaient (un appel explicite au contrôleur) — assigner une
# tâche ou une carte ne prévenait personne, sur aucun des six chemins.
#
# La règle vit dans le concern `Assigning` (la jointure), pas aux écrans :
# assignee_ids= construit la jointure sans contrôleur, le crochet est donc au
# seul endroit que TOUS les chemins traversent. Garde-fous : s'assigner
# soi-même = prendre, pas confier (silence) ; sans assigner (import, job) =
# silence ; une OCCURRENCE de série = mécanique, la série a déjà prévenu.
class AssignmentNotificationsTest < ActionDispatch::IntegrationTest
  setup do
    @qui_assigne = users(:one)
    @assigne = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @qui_assigne
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @qui_assigne)
    [ @qui_assigne, @assigne ].each { |u| @project.project_memberships.create!(user: u) }
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @qui_assigne).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @qui_assigne, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
  end

  def notifs(user) = Notification.where(recipient: user, kind: "assignment")

  def compose_todo(title: "Réparer la clôture")
    Recording.compose!(bucket: @project, creator: @qui_assigne, parent: @liste,
                       recordable: Todo.new, title: title)
  end

  test "assigner une TÂCHE notifie l'assigné immédiatement — jamais l'assigneur" do
    todo = compose_todo
    assert_difference -> { notifs(@assigne).count }, 1 do
      patch todo_path(todo), params: { todo: { title: todo.title, assignee_ids: [ "", @assigne.id.to_s ] }, contexte: "todoset" }
    end
    notification = notifs(@assigne).last
    assert_equal @qui_assigne, notification.actor
    assert_equal todo, notification.recording
    assert_empty notifs(@qui_assigne)
  end

  test "s'assigner soi-même, c'est prendre — silence" do
    todo = compose_todo
    assert_no_difference -> { notifs(@qui_assigne).count } do
      patch todo_path(todo), params: { todo: { title: todo.title, assignee_ids: [ "", @qui_assigne.id.to_s ] }, contexte: "todoset" }
    end
  end

  test "assigner une CARTE notifie pareil — le même concern, l'autre jointure" do
    table = @project.install_tool!(kind: "card_table", name: "Cartes", creator: @qui_assigne).root_recording
    column = table.children.detect { |c| c.recordable.kind == "normal" } || table.children.second
    card = Recording.compose!(bucket: @project, creator: @qui_assigne, parent: column,
                               recordable: Card.new, title: "Appeler le pépiniériste")
    assert_difference -> { notifs(@assigne).count }, 1 do
      card.recordable.update!(assignee_ids: [ @assigne.id ])
    end
  end

  test "une sous-tâche notifie UNE fois — le crochet remplace l'appel explicite, pas s'y ajoute" do
    todo = compose_todo
    assert_difference -> { notifs(@assigne).count }, 1 do
      post todo_subtasks_path(todo), params: { todo: { title: "Mesurer le grillage", assignee_ids: [ @assigne.id.to_s ] } }
    end
  end

  test "sans assigneur (import, job) : silence — la garde du concern double la sécurité d'import" do
    todo = compose_todo
    assert_no_difference -> { notifs(@assigne).count } do
      # `Current.user` a un REPLI sur la session — couper les DEUX, comme un
      # job ou un importeur (aucun contexte de requête).
      Current.set(user: nil, session: nil) do
        TodoAssignment.create!(todo: todo.recordable, user: @assigne)
      end
    end
  end

  test "une OCCURRENCE de série n'annonce pas ses assignations — la série a déjà prévenu" do
    series = Recording.compose!(bucket: @project, creator: @qui_assigne, parent: @liste,
                               recordable: Todo.new(due_on: Date.current, recurrence: "weekly", recurrence_role: "series"),
                               title: "Arroser la serre")
    series.recordable.assignee_ids = [ @assigne.id ]
    before = notifs(@assigne).count
    TodoSeries.new(series.recordable).seed!
    assert_equal before, notifs(@assigne).count,
      "la graine copie les assignés de la série sans re-notifier"
  end

  test "le moteur calme s'applique — silence total : l'assignation attend, elle ne se perd pas (#794)" do
    @assigne.silence_notifications!
    todo = compose_todo
    # #794 — « poussée » est le mot juste : c'est le PUSH qui est coupé pendant
    # « Chut… ». La notification, elle, est créée et retrouvée à la levée — une
    # assignation silencieusement effacée, c'est du travail qu'on n'apprend jamais.
    assert_difference -> { notifs(@assigne).count }, 1 do
      patch todo_path(todo), params: { todo: { title: todo.title, assignee_ids: [ "", @assigne.id.to_s ] }, contexte: "todoset" }
    end
    assert notifs(@assigne).order(:created_at).last.unread?
  end

  test "l'API assigne et notifie — même entonnoir, spine comprise" do
    todo = compose_todo
    token = ApiToken.create!(user: @qui_assigne, hub: @hub, name: "test", scopes: %w[projecto])
    assert_difference -> { notifs(@assigne).count }, 1 do
      patch "/api/v1/recordings/#{todo.id}/assignees", headers: { "Authorization" => "Bearer #{token.raw_token}" },
                                                       params: { assignee_ids: [ @assigne.id ] }
      assert_response :success
    end
  end
end
