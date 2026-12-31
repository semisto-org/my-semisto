require "test_helper"

# #790 — « Me prévenir quand une tâche est ajoutée à cette liste ». On POUVAIT
# s'abonner à une liste, mais rien n'en sortait jamais : `TodosController#create`
# ne notifiait pas. La règle est posée sur la SPINE, pas dans le contrôleur —
# c'est ce qui la rend vraie aussi pour l'API, là où les cartes, dont la règle
# vit au contrôleur, ne préviennent personne.
class TodoAddedNotificationsTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)
    @subscriber = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @author
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @author)
    [ @author, @subscriber ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @author).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @author, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier de printemps")
  end

  def additions(user) = Notification.where(recipient: user, kind: "todo_added")

  test "créer une tâche prévient les abonnés de la liste, jamais l'auteur" do
    @selected_list.subscribe!(@subscriber)

    assert_difference -> { additions(@subscriber).count }, 1 do
      post todolist_todos_path(@selected_list), params: { todo: { title: "Tailler les fruitiers" } }
    end

    notification = additions(@subscriber).last
    assert_equal @author, notification.actor
    assert_equal @selected_list, notification.recording, "la notification pointe la LISTE"
    assert_empty additions(@author), "on ne se prévient pas de sa propre tâche"
  end

  test "sans abonnement, personne n'est prévenu" do
    assert_no_difference -> { Notification.where(kind: "todo_added").count } do
      post todolist_todos_path(@selected_list), params: { todo: { title: "Commander le compost" } }
    end
  end

  # Le critère qui justifie l'étage : le même geste par l'API.
  test "la spine API prévient aussi" do
    @selected_list.subscribe!(@subscriber)
    token = ApiToken.create!(user: @author, hub: @hub, name: "test")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    assert_difference -> { additions(@subscriber).count }, 1 do
      post "/api/v1/recordings",
           params: { type: "Todo", project_id: @project.id, parent_id: @selected_list.id, title: "Par l'API" },
           headers: auth
    end
    assert_response :created
  end

  # Une tâche posée dans un GROUPE a bien été ajoutée à la liste : n'en être
  # informé qu'en suivant le sous-groupe serait une chausse-trappe.
  test "une tâche dans un groupe prévient les abonnés du groupe ET de la liste" do
    group = Recording.compose!(bucket: @project, creator: @author, parent: @selected_list,
                                recordable: TodoGroup.new, title: "Verger")
    @selected_list.subscribe!(@subscriber)
    group_follower = User.create!(email_address: "groupe@terranova.test", full_name: "Gaël Groupe",
                                     kind: "human", password: "password")
    Membership.find_or_create_by!(user: group_follower, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.create!(user: group_follower)
    group.subscribe!(group_follower)

    assert_difference -> { Notification.where(kind: "todo_added").count }, 2 do
      post todolist_todos_path(group), params: { todo: { title: "Pailler les pommiers" } }
    end
    assert_equal 1, additions(@subscriber).count
    assert_equal 1, additions(group_follower).count
  end

  test "une personne abonnée aux deux n'est prévenue qu'une fois" do
    group = Recording.compose!(bucket: @project, creator: @author, parent: @selected_list,
                                recordable: TodoGroup.new, title: "Verger")
    @selected_list.subscribe!(@subscriber)
    group.subscribe!(@subscriber)

    assert_difference -> { additions(@subscriber).count }, 1 do
      post todolist_todos_path(group), params: { todo: { title: "Pailler" } }
    end
  end

  test "le menu de la liste porte l'abonnement, nommé" do
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todolist-menu-notify]", text: /Me prévenir des nouvelles tâches/
  end

  test "la notification se lit en français" do
    @selected_list.subscribe!(@subscriber)
    post todolist_todos_path(@selected_list), params: { todo: { title: "Tailler" } }

    sign_in_as @subscriber
    post switch_hub_path(@hub)
    get panneau_notifications_path
    assert_response :success
    assert_match "a ajouté une tâche à", response.body
  end

  # Une reprise de masse ne doit pas arroser quarante boîtes.
  test "sans Current.user (import, job), aucune notification" do
    @selected_list.subscribe!(@subscriber)
    Current.reset

    assert_no_difference -> { Notification.where(kind: "todo_added").count } do
      Recording.compose!(bucket: @project, creator: @author, parent: @selected_list,
                         recordable: Todo.new, title: "Reprise legacy")
    end
  end
end
