require "test_helper"

# « Reassign someone's to-dos » — leur écran d'Adminland, décrit chez eux par
# « Use this when a coworker leaves or joins ». Trois actions : transférer,
# libérer, adjoindre. Bornables à un seul projet.
#
# Chez nous, rien : quand quelqu'un quittait l'association, son travail restait à
# son nom dans quinze projets et il fallait ouvrir chaque tâche, une par une.
class MassReassignmentTest < ActionDispatch::IntegrationTest
  setup do
    @leaving_member = users(:one)
    @taker = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @leaving_member
    post switch_hub_path(@hub)
    Membership.find_by(user: @leaving_member, hub: @hub).update!(role: "admin")

    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @leaving_member)
    @other_project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @leaving_member)
    @task = task_in(@project, "Tailler les pommiers")
    @task_elsewhere = task_in(@other_project, "Rempoter")
    @card = card_in(@project, "Réparer la serre")
  end

  # « L'écran compte avant d'agir » : le décompte (2 tâches, 1 carte) se prouve sur l'API que lit l'écran React
  # (`api_my_hub_settings_reassign_test`, « a person chosen, what it would touch, counted first »). La page v1 n'est
  # plus qu'une porte vers lui, qui garde la personne et le projet demandés.
  test "la page v1 mène à l'écran React avec la personne et le projet demandés" do
    get hub_settings_new_reassignment_path(person_id: @leaving_member.id, project_id: @project.id)
    assert_redirected_to "/app/hub/settings/reassign?person_id=#{@leaving_member.id}&project_id=#{@project.id}"

    get hub_settings_new_reassignment_path
    assert_redirected_to "/app/hub/settings/reassign"
  end

  test "la page v1 ne reprend ni une personne ni un projet d'un autre hub" do
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @leaving_member)
    foreign = User.create!(full_name: "Pau", email_address: "pau@exemple.org", password: "motdepasse123")

    get hub_settings_new_reassignment_path(person_id: @leaving_member.id, project_id: cat.id)
    assert_redirected_to "/app/hub/settings/reassign?person_id=#{@leaving_member.id}"

    get hub_settings_new_reassignment_path(person_id: foreign.id, project_id: @project.id)
    assert_redirected_to "/app/hub/settings/reassign?project_id=#{@project.id}"
  end

  test "transférer passe le travail à quelqu'un d'autre" do
    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "reassign", target_id: @taker.id)
    assert_redirected_to hub_settings_root_path

    assert_equal [ @taker ], @task.recordable.reload.assignees
    assert_equal [ @taker ], @card.recordable.reload.assignees
    assert_equal [ @taker ], @task_elsewhere.recordable.reload.assignees
  end

  test "on peut borner le transfert à un seul projet" do
    post hub_settings_reassignments_path(person_id: @leaving_member.id, project_id: @project.id,
                                      mass_action: "reassign", target_id: @taker.id)

    assert_equal [ @taker ], @task.recordable.reload.assignees
    assert_equal [ @leaving_member ], @task_elsewhere.recordable.reload.assignees,
      "borné à un projet, le geste ne doit pas déborder sur les autres"
  end

  test "libérer laisse les tâches sans personne" do
    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "unassign")

    assert_empty @task.recordable.reload.assignees
    assert_empty @card.recordable.reload.assignees
  end

  test "adjoindre garde la personne et ajoute l'autre" do
    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "add", target_id: @taker.id)

    assert_equal [ @leaving_member, @taker ].sort_by(&:id),
                 @task.recordable.reload.assignees.sort_by(&:id)
  end

  # Le cas qui casse une insertion naïve : la cible est DÉJÀ assignée. Transférer
  # doit alors retirer le doublon, pas violer l'unicité.
  test "transférer vers quelqu'un déjà assigné ne double pas la ligne" do
    @task.recordable.assignees << @taker

    assert_nothing_raised do
      post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "reassign", target_id: @taker.id)
    end
    assert_equal [ @taker ], @task.recordable.reload.assignees
  end

  test "adjoindre quelqu'un déjà assigné ne double pas non plus" do
    @task.recordable.assignees << @taker

    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "add", target_id: @taker.id)
    assert_equal 2, @task.recordable.reload.assignees.size
  end

  test "aucun débordement sur un autre hub" do
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @leaving_member)
    elsewhere = task_in(cat, "Feina catalana")

    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "reassign", target_id: @taker.id)

    assert_equal [ @leaving_member ], elsewhere.recordable.reload.assignees,
      "le bornage passe par la spine ; la table d'assignation seule ne sait rien du hub"
  end

  # Les gardes : un geste en bloc qui ne se rejoue pas ne part pas sur une
  # information manquante.
  test "transférer sans destinataire ne fait rien" do
    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "reassign")
    assert_response :unprocessable_content
    assert_equal [ @leaving_member ], @task.recordable.reload.assignees
  end

  test "on ne transfère pas quelqu'un vers lui-même" do
    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "reassign", target_id: @leaving_member.id)
    assert_response :unprocessable_content
  end

  test "une personne hors du hub n'est pas une cible" do
    foreign = User.create!(full_name: "Pau", email_address: "pau@example.org", password: "motdepasse123")

    post hub_settings_reassignments_path(person_id: @leaving_member.id, mass_action: "reassign", target_id: foreign.id)
    assert_response :unprocessable_content
    assert_equal [ @leaving_member ], @task.recordable.reload.assignees
  end

  test "un membre ordinaire n'accède pas à l'écran" do
    Membership.find_by(user: @leaving_member, hub: @hub).update_column(:role, "member")

    get hub_settings_new_reassignment_path(person_id: @leaving_member.id)
    assert_redirected_to root_path
  end

  test "Adminland mène à l'écran" do
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-reassign-link]", 1 do |nodes|
      assert_equal "/app/hub/settings/reassign", nodes.first["href"], "the v2 screen"
    end
  end

  # Complétude : si un troisième porteur d'assignation apparaît sur la spine, il
  # doit être traité ici — sinon le travail d'une personne qui part resterait à
  # son nom sur ce type-là, en silence.
  test "tous les porteurs d'assignation de la spine sont traités" do
    holders = Recording.recordable_types.select do |type|
      klass = type.safe_constantize
      klass&.reflect_on_association(:assignees).present?
    end

    assert_equal holders.sort, MassReassignment::ASSIGNABLE.keys.sort,
      "un type assignable non traité laisserait le travail du partant à son nom"
  end

  private

  def task_in(project, title)
    todoset = project.tools.find_by(kind: "todoset")&.root_recording ||
              project.install_tool!(kind: "todoset", name: "À faire", creator: @leaving_member).root_recording
    list = todoset.children.where(recordable_type: "Todolist").first ||
            Recording.compose!(bucket: project, creator: @leaving_member, parent: todoset,
                               recordable: Todolist.new, title: "Liste")
    recording = Recording.compose!(bucket: project, creator: @leaving_member, parent: list,
                                   recordable: Todo.new, title: title)
    recording.recordable.assignees << @leaving_member
    recording
  end

  def card_in(project, title)
    table = project.tools.find_by(kind: "card_table")&.root_recording ||
            project.install_tool!(kind: "card_table", name: "Tableau", creator: @leaving_member).root_recording
    column = table.children.where(recordable_type: "CardColumn").first
    recording = Recording.compose!(bucket: project, creator: @leaving_member, parent: column,
                                   recordable: Card.new, title: title)
    recording.recordable.assignees << @leaving_member
    recording
  end
end
