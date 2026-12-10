require "test_helper"

class TemplatesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @template = Project.create!(hub: @hub, name: "Type : Formation 2j", kind: "academy", creator: @user, is_template: true)
    @template.project_memberships.create!(user: @user)
    set = @template.install_tool!(kind: "todoset", name: "Préparation", creator: @user).root_recording
    @template.install_tool!(kind: "card_table", name: "Suivi", creator: @user)
    list = Recording.compose!(bucket: @template, creator: @user, parent: set, recordable: Todolist.new, title: "Avant la formation")
    [ "Réserver la salle", "Envoyer les convocations" ].each do |t|
      Recording.compose!(bucket: @template, creator: @user, parent: list, recordable: Todo.new, title: t)
    end
  end

  test "creating a project from a template clones its tools and to-do content" do
    assert_difference -> { Project.count }, 1 do
      post from_template_projects_path, params: { template_id: @template.id, name: "Formation Mars" }
    end
    project = Project.where(is_template: false).order(:created_at).last
    assert_equal "Formation Mars", project.name
    assert_equal "academy", project.kind
    assert project.tools.exists?(kind: "todoset")
    assert project.tools.exists?(kind: "card_table")

    todoset = project.tools.find_by(kind: "todoset").root_recording
    list = todoset.children.where(recordable_type: "Todolist").first
    assert_equal "Avant la formation", list.title
    assert_equal 2, list.children.where(recordable_type: "Todo").count
  end

  test "templates are listed on Home and excluded from the normal grid" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_match "Créer depuis un template", response.body
    assert_match "Type : Formation 2j", response.body
  end

  # 1094 — « enregistrer comme template » depuis la page projet (parité Basecamp).
  # #809 — le geste a changé de NATURE : il ne bascule plus `is_template` sur le
  # projet lui-même (qui quittait alors la grille d'accueil, et « enregistrer
  # comme modèle » voulait dire « perdre ce projet de vue »), il en fait une
  # COPIE. Ce test disait l'ancienne mécanique ; il dit maintenant la nouvelle.
  test "un projet s'enregistre comme modèle par COPIE, et reste un projet" do
    project = Project.create!(hub: @hub, name: "Cercle ordinaire", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    assert_not project.is_template?

    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-save-as-template]"

    assert_difference -> { @hub.projects.where(is_template: true).count }, 1 do
      post save_as_template_project_path(project)
    end

    assert_not project.reload.is_template?, "l'original reste un projet ordinaire"
    assert_equal I18n.t("ui.template_copy_name", name: "Cercle ordinaire"),
                 @hub.projects.where(is_template: true).order(:id).last.name
  end

  # La porte dérobée qui restait ouverte : `update` permettait `is_template`, si
  # bien qu'un PATCH forgé faisait encore disparaître un projet de l'accueil.
  test "un PATCH forgé ne transforme plus un projet en modèle" do
    project = Project.create!(hub: @hub, name: "Cercle ordinaire", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)

    patch project_path(project), params: { project: { is_template: true } }
    assert_not project.reload.is_template?
  end
end
