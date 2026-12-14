require "test_helper"

# « Reassign someone's to-dos » — leur écran d'Adminland, décrit chez eux par
# « Use this when a coworker leaves or joins ». Trois actions : transférer,
# libérer, adjoindre. Bornables à un seul projet.
#
# Chez nous, rien : quand quelqu'un quittait l'association, son travail restait à
# son nom dans quinze projets et il fallait ouvrir chaque tâche, une par une.
class MassReassignmentTest < ActionDispatch::IntegrationTest
  setup do
    @partant = users(:one)
    @repreneur = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @partant
    post switch_hub_path(@hub)
    Membership.find_by(user: @partant, hub: @hub).update!(role: "admin")

    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @partant)
    @autre_projet = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @partant)
    @tache = tache_dans(@projet, "Tailler les pommiers")
    @tache_ailleurs = tache_dans(@autre_projet, "Rempoter")
    @carte = carte_dans(@projet, "Réparer la serre")
  end

  # « L'écran compte avant d'agir » : le décompte (2 tâches, 1 carte) se prouve sur l'API que lit l'écran React
  # (`api_my_hub_settings_reassign_test`, « a person chosen, what it would touch, counted first »). La page v1 n'est
  # plus qu'une porte vers lui, qui garde la personne et le projet demandés.
  test "la page v1 mène à l'écran React avec la personne et le projet demandés" do
    get hub_settings_new_reassignment_path(person_id: @partant.id, project_id: @projet.id)
    assert_redirected_to "/app/hub/settings/reassign?person_id=#{@partant.id}&project_id=#{@projet.id}"

    get hub_settings_new_reassignment_path
    assert_redirected_to "/app/hub/settings/reassign"
  end

  test "la page v1 ne reprend ni une personne ni un projet d'un autre hub" do
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @partant)
    etranger = User.create!(full_name: "Pau", email_address: "pau@exemple.org", password: "motdepasse123")

    get hub_settings_new_reassignment_path(person_id: @partant.id, project_id: cat.id)
    assert_redirected_to "/app/hub/settings/reassign?person_id=#{@partant.id}"

    get hub_settings_new_reassignment_path(person_id: etranger.id, project_id: @projet.id)
    assert_redirected_to "/app/hub/settings/reassign?project_id=#{@projet.id}"
  end

  test "transférer passe le travail à quelqu'un d'autre" do
    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "reassign", target_id: @repreneur.id)
    assert_redirected_to hub_settings_root_path

    assert_equal [ @repreneur ], @tache.recordable.reload.assignees
    assert_equal [ @repreneur ], @carte.recordable.reload.assignees
    assert_equal [ @repreneur ], @tache_ailleurs.recordable.reload.assignees
  end

  test "on peut borner le transfert à un seul projet" do
    post hub_settings_reassignments_path(person_id: @partant.id, project_id: @projet.id,
                                      mass_action: "reassign", target_id: @repreneur.id)

    assert_equal [ @repreneur ], @tache.recordable.reload.assignees
    assert_equal [ @partant ], @tache_ailleurs.recordable.reload.assignees,
      "borné à un projet, le geste ne doit pas déborder sur les autres"
  end

  test "libérer laisse les tâches sans personne" do
    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "unassign")

    assert_empty @tache.recordable.reload.assignees
    assert_empty @carte.recordable.reload.assignees
  end

  test "adjoindre garde la personne et ajoute l'autre" do
    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "add", target_id: @repreneur.id)

    assert_equal [ @partant, @repreneur ].sort_by(&:id),
                 @tache.recordable.reload.assignees.sort_by(&:id)
  end

  # Le cas qui casse une insertion naïve : la cible est DÉJÀ assignée. Transférer
  # doit alors retirer le doublon, pas violer l'unicité.
  test "transférer vers quelqu'un déjà assigné ne double pas la ligne" do
    @tache.recordable.assignees << @repreneur

    assert_nothing_raised do
      post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "reassign", target_id: @repreneur.id)
    end
    assert_equal [ @repreneur ], @tache.recordable.reload.assignees
  end

  test "adjoindre quelqu'un déjà assigné ne double pas non plus" do
    @tache.recordable.assignees << @repreneur

    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "add", target_id: @repreneur.id)
    assert_equal 2, @tache.recordable.reload.assignees.size
  end

  test "aucun débordement sur un autre hub" do
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @partant)
    ailleurs = tache_dans(cat, "Feina catalana")

    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "reassign", target_id: @repreneur.id)

    assert_equal [ @partant ], ailleurs.recordable.reload.assignees,
      "le bornage passe par la spine ; la table d'assignation seule ne sait rien du hub"
  end

  # Les gardes : un geste en bloc qui ne se rejoue pas ne part pas sur une
  # information manquante.
  test "transférer sans destinataire ne fait rien" do
    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "reassign")
    assert_response :unprocessable_content
    assert_equal [ @partant ], @tache.recordable.reload.assignees
  end

  test "on ne transfère pas quelqu'un vers lui-même" do
    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "reassign", target_id: @partant.id)
    assert_response :unprocessable_content
  end

  test "une personne hors du hub n'est pas une cible" do
    etranger = User.create!(full_name: "Pau", email_address: "pau@example.org", password: "motdepasse123")

    post hub_settings_reassignments_path(person_id: @partant.id, mass_action: "reassign", target_id: etranger.id)
    assert_response :unprocessable_content
    assert_equal [ @partant ], @tache.recordable.reload.assignees
  end

  test "un membre ordinaire n'accède pas à l'écran" do
    Membership.find_by(user: @partant, hub: @hub).update_column(:role, "member")

    get hub_settings_new_reassignment_path(person_id: @partant.id)
    assert_redirected_to root_path
  end

  test "Adminland mène à l'écran" do
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-reassign-link]", 1 do |noeuds|
      assert_equal "/app/hub/settings/reassign", noeuds.first["href"], "the v2 screen"
    end
  end

  # Complétude : si un troisième porteur d'assignation apparaît sur la spine, il
  # doit être traité ici — sinon le travail d'une personne qui part resterait à
  # son nom sur ce type-là, en silence.
  test "tous les porteurs d'assignation de la spine sont traités" do
    porteurs = Recording.recordable_types.select do |type|
      klass = type.safe_constantize
      klass&.reflect_on_association(:assignees).present?
    end

    assert_equal porteurs.sort, MassReassignment::ASSIGNABLE.keys.sort,
      "un type assignable non traité laisserait le travail du partant à son nom"
  end

  private

  def tache_dans(projet, titre)
    todoset = projet.tools.find_by(kind: "todoset")&.root_recording ||
              projet.install_tool!(kind: "todoset", name: "À faire", creator: @partant).root_recording
    liste = todoset.children.where(recordable_type: "Todolist").first ||
            Recording.compose!(bucket: projet, creator: @partant, parent: todoset,
                               recordable: Todolist.new, title: "Liste")
    recording = Recording.compose!(bucket: projet, creator: @partant, parent: liste,
                                   recordable: Todo.new, title: titre)
    recording.recordable.assignees << @partant
    recording
  end

  def carte_dans(projet, titre)
    table = projet.tools.find_by(kind: "card_table")&.root_recording ||
            projet.install_tool!(kind: "card_table", name: "Tableau", creator: @partant).root_recording
    colonne = table.children.where(recordable_type: "CardColumn").first
    recording = Recording.compose!(bucket: projet, creator: @partant, parent: colonne,
                                   recordable: Card.new, title: titre)
    recording.recordable.assignees << @partant
    recording
  end
end
