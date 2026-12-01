require "test_helper"

# ISC-133 — PROBE des notifications de sous-tâche.
#
# Ce fichier existe parce que Michael a répondu « à tester plus tard, il me faut un
# deuxième utilisateur » : un comportement qui exige deux comptes se vérifie mal à
# la main et s'oublie facilement. Les trois comportements sont donc épinglés ici,
# avec un abonné, un NON-abonné et un assigné distinct de l'auteur.
class SubtaskNotificationsTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)      # celui qui agit
    @watcher = users(:two)     # abonné de la carte
    @outsider = User.create!(email_address: "dehors@terranova.test", full_name: "Dora Dehors",
                             kind: "human", password: "password")
    @hub = hubs(:wallonie)
    sign_in_as @author
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
    [ @author, @watcher, @outsider ].each { |u| @project.project_memberships.create!(user: u) }
    Membership.find_or_create_by!(user: @watcher, hub: @hub) { |m| m.role = "member" }
    Membership.find_or_create_by!(user: @outsider, hub: @hub) { |m| m.role = "member" }

    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @author).root_recording
    column = table.children.where(recordable_type: "CardColumn").order(:position).first
    @card = Recording.compose!(bucket: @project, creator: @author, parent: column,
                              recordable: Card.new, title: "Réparer la clôture")
    @card.subscribe!(@watcher) # l'abonné ; @outsider ne suit rien
  end

  def notifications_for(user, kind:) = Notification.where(recipient: user, kind: kind)

  test "un abonné est prévenu de l'AJOUT d'une sous-tâche ; un non-abonné ne l'est pas" do
    assert_difference -> { notifications_for(@watcher, kind: "subtask_added").count }, 1 do
      assert_no_difference -> { notifications_for(@outsider, kind: "subtask_added").count } do
        post card_subtasks_path(@card), params: { todo: { title: "Commander le grillage" } }
      end
    end
    notification = notifications_for(@watcher, kind: "subtask_added").last
    assert_equal @author, notification.actor
    assert_equal @card, notification.recording, "la notification pointe la CARTE, pas la sous-tâche"
  end

  test "l'auteur ne se notifie jamais lui-même, même s'il suit la carte" do
    @card.subscribe!(@author)
    assert_no_difference -> { notifications_for(@author, kind: "subtask_added").count } do
      post card_subtasks_path(@card), params: { todo: { title: "Sans écho" } }
    end
  end

  test "un abonné est prévenu de la COMPLÉTION d'une sous-tâche" do
    post card_subtasks_path(@card), params: { todo: { title: "Poser les piquets" } }
    subtask = @card.children.where(recordable_type: "Todo").last

    assert_difference -> { notifications_for(@watcher, kind: "subtask_completed").count }, 1 do
      assert_no_difference -> { notifications_for(@outsider, kind: "subtask_completed").count } do
        patch todo_path(subtask)
      end
    end
    assert subtask.recordable.reload.completed?
    assert_equal @card, notifications_for(@watcher, kind: "subtask_completed").last.recording
  end

  test "l'ASSIGNÉ d'une sous-tâche reçoit sa notification d'assignation" do
    assert_difference -> { notifications_for(@watcher, kind: "assignment").count }, 1 do
      post card_subtasks_path(@card), params: { todo: { title: "Élaguer", assignee_ids: [ @watcher.id ] } }
    end
    subtask = @card.children.where(recordable_type: "Todo").last
    notification = notifications_for(@watcher, kind: "assignment").last
    assert_equal subtask, notification.recording, "l'assignation pointe la SOUS-TÂCHE, pas la carte"
    assert_equal @author, notification.actor
  end

  # Doctrine calme (ISC-44) — c'est le cas qui distingue une notification utile
  # d'un doublon : l'assigné qui suit aussi la carte n'est prévenu QU'UNE fois.
  test "un assigné qui suit la carte reçoit l'assignation, pas l'ajout en plus" do
    assert_difference -> { notifications_for(@watcher, kind: "assignment").count }, 1 do
      assert_no_difference -> { notifications_for(@watcher, kind: "subtask_added").count } do
        post card_subtasks_path(@card), params: { todo: { title: "Une seule fois", assignee_ids: [ @watcher.id ] } }
      end
    end
  end

  test "la notification apparaît dans la barre latérale, libellée en français" do
    post card_subtasks_path(@card), params: { todo: { title: "Visible en barre" } }
    sign_in_as @watcher
    post switch_hub_path(@hub)

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-item]", minimum: 1
    assert_includes response.body, I18n.t("ui.notif_subtask_added")
    # …et jamais le nom de kind brut.
    assert_not_includes response.body, "subtask_added</"
  end

  test "une to-do de premier niveau ne déclenche PAS de notification de sous-tâche" do
    set = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @author).root_recording
    list = Recording.compose!(bucket: @project, creator: @author, parent: set, recordable: Todolist.new, title: "Liste")
    todo = Recording.compose!(bucket: @project, creator: @author, parent: list, recordable: Todo.new, title: "Tâche libre")
    todo.subscribe!(@watcher)

    assert_no_difference -> { Notification.where(recipient: @watcher, kind: "subtask_completed").count } do
      patch todo_path(todo)
    end
    assert todo.recordable.reload.completed?
  end

  test "« Shhh » DIFFÈRE la notification de sous-tâche, le mute d'un kind la tue (#794)" do
    # #794 — le silence global met les alertes en pause ; la notification naît
    # quand même et attend. Le mute d'un KIND, lui, reste une suppression : c'est
    # « je ne veux pas de ce genre de notification », pas « pas maintenant ».
    @watcher.update!(notifications_silenced_at: Time.current)
    assert_difference -> { notifications_for(@watcher, kind: "subtask_added").count }, 1 do
      post card_subtasks_path(@card), params: { todo: { title: "Silencée" } }
    end

    @watcher.update!(notifications_silenced_at: nil, muted_notification_kinds: [ "assignment" ])
    assert_no_difference -> { notifications_for(@watcher, kind: "assignment").count } do
      post card_subtasks_path(@card), params: { todo: { title: "Assignation tue", assignee_ids: [ @watcher.id ] } }
    end
  end
end
