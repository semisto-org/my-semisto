require "application_system_test_case"

# #884 — au navigateur : le geste d'archivage LAISSE LA POPUP OUVERTE. C'est un
# état d'interface, donc l'oracle est la présence de la popup, pas l'URL.
# Sert aussi à produire les captures jointes à la PR.
class MyTasks884SystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    @autre = User.create!(email_address: "mailys-884@terranova.test",
                          password: "password-884-1234", full_name: "Maïlys Vanloo")
    Membership.create!(user: @autre, hub: @hub, role: "member")

    @hub.ensure_default_poles!
    academy = @hub.poles.find { |p| p.canonical_key == "academy" }
    design = @hub.poles.find { |p| p.canonical_key == "design_lab" }
    @p_academy = projet("Cursus 2026-2027", academy)
    @p_design = projet("Jardin Dupont", design)
    @p_sans = projet("Cercle IT", nil)

    tache(@p_academy, "Préparer la session de septembre")
    tache(@p_design, "Relever le terrain")
    tache(@p_sans, "Migrer le DNS")
    tache(@p_academy, "Relire le programme", assignee: @autre)
  end

  def projet(name, pole)
    p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user, pole: pole)
    p.project_memberships.find_or_create_by!(user: @user)
    p.project_memberships.find_or_create_by!(user: @autre)
    p
  end

  def tache(project, title, assignee: @user)
    todoset = project.tools.find_by(kind: "todoset")&.root_recording ||
              project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    list = todoset.children.find { |c| c.recordable_type == "Todolist" } ||
            Recording.compose!(bucket: project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Plantation")
    rec = Recording.compose!(bucket: project, creator: @user, parent: list,
                             recordable: Todo.new, title: title)
    # `assigner:` explicite : « Ce que j'ai confié » se lit sur la LIGNE
    # d'assignation (`confiees_par`), pas sur la liste d'assignés. Sans lui, une
    # tâche confiée à quelqu'un d'autre n'apparaîtrait nulle part — et le test
    # de l'onglet mesurerait le vide.
    TodoAssignment.create!(todo: rec.recordable, user: assignee, assigner: @user)
    rec
  end

  def capture_ecran(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}.png").to_s)
  end

  test "archiver depuis la popup : la tâche part, la popup reste" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-tasks]"
    assert_selector "[data-testid=up-next]", wait: ATTENTE_SERVEUR
    assert_text "Préparer la session de septembre"
    capture_ecran("884-popup-mes-taches")

    accept_confirm do
      first("[data-testid=my-task-archive]").click
    end

    # LA POPUP EST TOUJOURS LÀ — c'est l'oracle, pas l'URL.
    assert_selector "[data-testid=up-next]", wait: ATTENTE_SERVEUR
    # …et une tâche de moins.
    assert_equal 2, Recording.where(recordable_type: "Todo", status: "active")
                             .where(bucket_type: "Project", bucket_id: Project.where(hub_id: @hub.id).select(:id))
                             .count { |r| r.recordable.assignees.include?(@user) }
    capture_ecran("884-apres-archivage")
  end

  test "l'onglet confié montre le même gabarit de ligne" do
    sign_in_as @user
    visit my_assigned_tasks_path(ancienne: 1)
    assert_selector "[data-testid=assigned-task]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=assigned-task-project][data-pole=academy]"
    capture_ecran("884-onglet-confie")
  end

  test "la page pleine montre les prioritaires détachées et les pastilles colorées" do
    sign_in_as @user
    visit my_tasks_path(ancienne: 1)
    assert_selector "[data-testid=up-next]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=my-tasks-others-title]"
    assert_selector "[data-testid=my-tasks-project-name][data-pole=academy]"
    assert_selector "[data-testid=my-tasks-project-name][data-pole=design_lab]"
    assert_selector "[data-testid=my-tasks-project-name][data-pole=default]"
    capture_ecran("884-page-pleine")
  end
end
