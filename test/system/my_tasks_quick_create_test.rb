require "application_system_test_case"

# 2026-10-27 (Michael) — la création rapide dans la popup « Mes tâches », par le
# geste RÉEL : le bouton ouvre le formulaire, la pastille de destination change
# le champ montré, et on crée sans jamais quitter la popup.
class MyTasksQuickCreateTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.install_tool!(kind: "todoset", name: "À faire", creator: @user)
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    type = @hub.meeting_types.create!(name: "Cercle Pépinière")
    at_time = 3.days.from_now.change(hour: 14)
    @meeting = Recording.compose!(bucket: @project, creator: @user, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: at_time, ends_at: at_time + 2.hours, meeting_type: type),
      title: "Cercle Pépinière de novembre").recordable
    @meeting.designate_organizers!([ @user.id ])
    sign_in_as @user
  end

  def open_popup
    visit calendar_path(ancienne: 1)
    find("[data-testid=tray-toggle-tasks]").click
    assert_selector "[data-testid=my-tasks-popup]", visible: true
    wait_for_stimulus("quick-task")
  end

  test "créer une tâche de projet, un point de réunion et un rappel sans quitter la popup" do
    open_popup
    departure = current_path

    find("[data-testid=quick-task-open]").click
    assert_selector "[data-testid=quick-task-title]", visible: true
    # Par défaut « Dans un projet » : le champ réunion est masqué.
    assert_selector "[data-testid=quick-task-panel-project]", visible: true
    assert_no_selector "[data-testid=quick-task-panel-meeting]", visible: true

    find("[data-testid=quick-task-title]").fill_in(with: "Commander les tuteurs")
    find("[data-testid=quick-task-project-button]").click
    find("[data-testid=quick-task-project-list]").find("button", text: "Verger nord").click
    screenshot_desktop("1-nouvelle-tache-projet")
    find("[data-testid=quick-task-submit]").click
    assert_selector "[data-testid=quick-task-done]", text: "Tâche ajoutée à « Verger nord »"
    assert_selector "[data-testid=my-task]", text: "Commander les tuteurs"
    assert_equal departure, current_path

    # Pour une réunion : l'échéance disparaît, la liste des réunions apparaît.
    find("label", text: "Pour une réunion").click
    assert_selector "[data-testid=quick-task-meeting]", visible: true
    assert_no_selector "[data-testid=quick-task-due]", visible: true
    find("[data-testid=quick-task-title]").fill_in(with: "Budget plants 2027")
    find("[data-testid=quick-task-meeting]").find("option", text: /Cercle Pépinière de novembre/).select_option
    screenshot_desktop("2-nouvelle-tache-reunion")
    find("[data-testid=quick-task-submit]").click
    assert_selector "[data-testid=quick-task-done]", text: "Point ajouté à l'ordre du jour"
    assert_eventually(1) { @meeting.agenda_items.count }

    # Rappel perso.
    find("label", text: "Rappel perso").click
    find("[data-testid=quick-task-title]").fill_in(with: "Rappeler le notaire")
    find("[data-testid=quick-task-submit]").click
    assert_selector "[data-testid=my-reminder]", text: "Rappeler le notaire"
    screenshot_desktop("3-rappel-dans-mes-taches")
    assert_equal departure, current_path
  end

  private

  # Le projet ne demande que la vue large (instructions du projet).
  def screenshot_desktop(name)
    dir = Rails.root.join("tmp", "screenshots", "mes-taches-creation")
    FileUtils.mkdir_p(dir)
    page.driver.browser.manage.window.resize_to(*DESKTOP)
    page.save_screenshot(dir.join("#{name}-desktop.png").to_s)
  end
end
