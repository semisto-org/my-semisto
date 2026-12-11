require "test_helper"

# #790 — « Me prévenir quand une tâche est ajoutée à cette liste ». On POUVAIT
# s'abonner à une liste, mais rien n'en sortait jamais : `TodosController#create`
# ne notifiait pas. La règle est posée sur la SPINE, pas dans le contrôleur —
# c'est ce qui la rend vraie aussi pour l'API, là où les cartes, dont la règle
# vit au contrôleur, ne préviennent personne.
class TodoAddedNotificationsTest < ActionDispatch::IntegrationTest
  setup do
    @auteur = users(:one)
    @abonne = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @auteur
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @auteur)
    [ @auteur, @abonne ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @auteur).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @auteur, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier de printemps")
  end

  def ajouts(user) = Notification.where(recipient: user, kind: "todo_added")

  test "créer une tâche prévient les abonnés de la liste, jamais l'auteur" do
    @liste.subscribe!(@abonne)

    assert_difference -> { ajouts(@abonne).count }, 1 do
      post todolist_todos_path(@liste), params: { todo: { title: "Tailler les fruitiers" } }
    end

    notification = ajouts(@abonne).last
    assert_equal @auteur, notification.actor
    assert_equal @liste, notification.recording, "la notification pointe la LISTE"
    assert_empty ajouts(@auteur), "on ne se prévient pas de sa propre tâche"
  end

  test "sans abonnement, personne n'est prévenu" do
    assert_no_difference -> { Notification.where(kind: "todo_added").count } do
      post todolist_todos_path(@liste), params: { todo: { title: "Commander le compost" } }
    end
  end

  # Le critère qui justifie l'étage : le même geste par l'API.
  test "la spine API prévient aussi" do
    @liste.subscribe!(@abonne)
    token = ApiToken.create!(user: @auteur, hub: @hub, name: "test")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    assert_difference -> { ajouts(@abonne).count }, 1 do
      post "/api/v1/recordings",
           params: { type: "Todo", project_id: @project.id, parent_id: @liste.id, title: "Par l'API" },
           headers: auth
    end
    assert_response :created
  end

  # Une tâche posée dans un GROUPE a bien été ajoutée à la liste : n'en être
  # informé qu'en suivant le sous-groupe serait une chausse-trappe.
  test "une tâche dans un groupe prévient les abonnés du groupe ET de la liste" do
    groupe = Recording.compose!(bucket: @project, creator: @auteur, parent: @liste,
                                recordable: TodoGroup.new, title: "Verger")
    @liste.subscribe!(@abonne)
    suiveur_du_groupe = User.create!(email_address: "groupe@terranova.test", full_name: "Gaël Groupe",
                                     kind: "human", password: "password")
    Membership.find_or_create_by!(user: suiveur_du_groupe, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.create!(user: suiveur_du_groupe)
    groupe.subscribe!(suiveur_du_groupe)

    assert_difference -> { Notification.where(kind: "todo_added").count }, 2 do
      post todolist_todos_path(groupe), params: { todo: { title: "Pailler les pommiers" } }
    end
    assert_equal 1, ajouts(@abonne).count
    assert_equal 1, ajouts(suiveur_du_groupe).count
  end

  test "une personne abonnée aux deux n'est prévenue qu'une fois" do
    groupe = Recording.compose!(bucket: @project, creator: @auteur, parent: @liste,
                                recordable: TodoGroup.new, title: "Verger")
    @liste.subscribe!(@abonne)
    groupe.subscribe!(@abonne)

    assert_difference -> { ajouts(@abonne).count }, 1 do
      post todolist_todos_path(groupe), params: { todo: { title: "Pailler" } }
    end
  end

  test "le menu de la liste porte l'abonnement, nommé" do
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todolist-menu-notify]", text: /Me prévenir des nouvelles tâches/
  end

  test "la notification se lit en français" do
    @liste.subscribe!(@abonne)
    post todolist_todos_path(@liste), params: { todo: { title: "Tailler" } }

    sign_in_as @abonne
    post switch_hub_path(@hub)
    get panneau_notifications_path
    assert_response :success
    assert_match "a ajouté une tâche à", response.body
  end

  # Une reprise de masse ne doit pas arroser quarante boîtes.
  test "sans Current.user (import, job), aucune notification" do
    @liste.subscribe!(@abonne)
    Current.reset

    assert_no_difference -> { Notification.where(kind: "todo_added").count } do
      Recording.compose!(bucket: @project, creator: @auteur, parent: @liste,
                         recordable: Todo.new, title: "Reprise legacy")
    end
  end
end
