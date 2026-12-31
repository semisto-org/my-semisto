require "test_helper"

# Relecture de #292 : copier ou déplacer une tâche vers un autre projet ne doit pas assigner (ni
# prévenir) quelqu'un qui n'est pas membre du projet d'arrivée. `Recording#copy_to_list!` recopiait
# `assignee_ids` sans les croiser avec `assignable_users` du projet d'arrivée : une copie vers un
# projet sur invitation notifiait un non-membre (`Assigning#notify_assignee`). `move_to_list!`,
# `nest_under_todo!` et `unnest_to_list!` gardaient, eux, les assignés d'origine.
#
# La borne est celle de #292 (`TodoComposer.borner_assignes!`) : `Project#assignable_users`, tout le
# hub pour un projet ouvert, les membres seulement pour un projet sur invitation.
class AssignesInterProjetsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @dehors = User.create!(email_address: "dehors@exemple.org", full_name: "Dehors Exemple", password: "secret-secret-1")
    @hub.memberships.create!(user: @dehors, role: "member")
    sign_in_as @admin
    post switch_hub_path(@hub)

    @ouvert = Project.create!(hub: @hub, name: "Verger ouvert", kind: "circle", creator: @admin, access: "all_access")
    @ouvert.project_memberships.create!(user: @admin)
    @ferme = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle", creator: @admin, access: "invite_only")
    [ @admin, @membre ].each { |u| @ferme.project_memberships.create!(user: u) }
    assert_not_includes @ferme.assignable_users.ids, @dehors.id, "prémisse : le non-membre ne voit pas le projet fermé"

    @liste_ouverte = liste_dans(@ouvert)
    @liste_fermee = liste_dans(@ferme)
    @todo = tache_assignee_a_deux(@liste_ouverte)
  end

  def liste_dans(project)
    set = project.install_tool!(kind: "todoset", name: "À faire", creator: @admin).root_recording
    Recording.compose!(bucket: project, creator: @admin, parent: set, recordable: Todolist.new, title: "Semis")
  end

  # Une tâche d'un projet ouvert, confiée à un membre du projet fermé ET à un non-membre.
  def tache_assignee_a_deux(list, titre: "Greffer les pommiers")
    todo = Recording.compose!(bucket: list.bucket, creator: @admin, parent: list, recordable: Todo.new, title: titre)
    Current.set(user: @admin, hub: @hub) { todo.recordable.assignee_ids = [ @membre.id, @dehors.id ] }
    todo
  end

  def notifications_de(user) = Notification.where(recipient: user, kind: "assignment")

  test "copier vers un projet sur invitation : le non-membre n'est ni assigné ni prévenu, le membre est gardé" do
    assert_no_difference -> { notifications_de(@dehors).count } do
      assert_difference -> { notifications_de(@membre).count }, 1 do
        patch copy_recording_path(@todo), params: { destination_parent_id: @liste_fermee.id }
      end
    end

    copy = @liste_fermee.children.where(recordable_type: "Todo").order(:created_at).last
    assert_equal "Greffer les pommiers", copy.title
    assert_equal [ @membre.id ], copy.recordable.assignee_ids
    assert_equal [ @membre.id, @dehors.id ].sort, @todo.recordable.reload.assignee_ids.sort, "l'original ne bouge pas"
  end

  test "copier vers un autre projet ouvert : tout le hub reste assignable, les deux sont gardés" do
    other = Project.create!(hub: @hub, name: "Potager ouvert", kind: "circle", creator: @admin, access: "all_access")
    list = liste_dans(other)
    patch copy_recording_path(@todo), params: { destination_parent_id: list.id }

    copy = list.children.where(recordable_type: "Todo").order(:created_at).last
    assert_equal [ @membre.id, @dehors.id ].sort, copy.recordable.assignee_ids.sort
  end

  test "déplacer vers un projet sur invitation : le non-membre perd son assignation, le membre la garde" do
    patch move_recording_path(@todo), params: { destination_parent_id: @liste_fermee.id }

    @todo.reload
    assert_equal @ferme.id, @todo.bucket_id
    assert_equal [ @membre.id ], @todo.recordable.assignee_ids
    assert_empty TodoAssignment.where(user: @dehors, todo: @todo.recordable)
  end

  test "déplacer une tâche : ses sous-tâches perdent aussi leurs assignés non membres" do
    under = Recording.compose!(bucket: @ouvert, creator: @admin, parent: @todo, recordable: Todo.new, title: "Scier le porte-greffe")
    Current.set(user: @admin, hub: @hub) { under.recordable.assignee_ids = [ @membre.id, @dehors.id ] }

    @todo.move_to_list!(@liste_fermee, actor: @admin)

    assert_equal @ferme.id, under.reload.bucket_id
    assert_equal [ @membre.id ], under.recordable.assignee_ids
  end

  test "déplacer dans le même projet ne touche à aucune assignation" do
    other_list = Recording.compose!(bucket: @ouvert, creator: @admin, parent: @liste_ouverte.parent,
                                     recordable: Todolist.new, title: "Taille")
    @todo.move_to_list!(other_list, actor: @admin)

    assert_equal [ @membre.id, @dehors.id ].sort, @todo.reload.recordable.assignee_ids.sort
  end

  test "déplacer une liste vers un projet sur invitation : ses tâches et sous-tâches perdent les non-membres, sans notification" do
    under = Recording.compose!(bucket: @ouvert, creator: @admin, parent: @todo, recordable: Todo.new, title: "Scier le porte-greffe")
    Current.set(user: @admin, hub: @hub) { under.recordable.assignee_ids = [ @membre.id, @dehors.id ] }

    assert_no_difference -> { Notification.where(recipient: @dehors).count } do
      @liste_ouverte.move_to_project!(@ferme, actor: @admin)
    end

    assert_equal [ @ferme.id ] * 3, [ @liste_ouverte, @todo, under ].map { |r| r.reload.bucket_id }
    assert_equal [ @membre.id ], @todo.recordable.assignee_ids
    assert_equal [ @membre.id ], under.recordable.assignee_ids
  end

  test "déplacer l'outil To-dos vers un projet sur invitation : même borne, tâches libres comprises" do
    free = Recording.compose!(bucket: @ouvert, creator: @admin, parent: @ouvert.tools.find_by(kind: "todoset").root_recording.loose_todolist!(creator: @admin),
                               recordable: Todo.new, title: "Tâche libre")
    Current.set(user: @admin, hub: @hub) { free.recordable.assignee_ids = [ @membre.id, @dehors.id ] }

    @ouvert.tools.find_by(kind: "todoset").root_recording.move_tool_contents_to!(@ferme, actor: @admin)

    assert_equal [ @membre.id ], @todo.reload.recordable.assignee_ids
    assert_equal @ferme.id, free.reload.bucket_id
    assert_equal [ @membre.id ], free.recordable.assignee_ids
  end

  test "déplacer une liste dans le même projet ne touche à aucune assignation" do
    @liste_ouverte.move_to_project!(@ouvert, actor: @admin)
    assert_equal [ @membre.id, @dehors.id ].sort, @todo.reload.recordable.assignee_ids.sort
  end

  test "imbriquer sous une tâche d'un projet sur invitation : le non-membre perd son assignation, le membre la garde" do
    host = Recording.compose!(bucket: @ferme, creator: @admin, parent: @liste_fermee, recordable: Todo.new, title: "Hôte")

    @todo.nest_under_todo!(host, actor: @admin)

    @todo.reload
    assert_equal [ @ferme.id, host.id ], [ @todo.bucket_id, @todo.parent_id ]
    assert_equal [ @membre.id ], @todo.recordable.assignee_ids
  end

  test "promouvoir une sous-tâche vers une liste d'un projet sur invitation : même borne" do
    host = tache_assignee_a_deux(@liste_ouverte, titre: "Porteuse")
    under = Recording.compose!(bucket: @ouvert, creator: @admin, parent: host, recordable: Todo.new, title: "Sous-tâche")
    Current.set(user: @admin, hub: @hub) { under.recordable.assignee_ids = [ @membre.id, @dehors.id ] }

    under.unnest_to_list!(@liste_fermee, actor: @admin)

    under.reload
    assert_equal @ferme.id, under.bucket_id
    assert_equal [ @membre.id ], under.recordable.assignee_ids
  end
end
