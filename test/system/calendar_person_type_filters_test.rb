require "application_system_test_case"

# #821 — les deux nouvelles commandes du calendrier général, VUES : le sélecteur
# de personne à côté de Moi / Tout le monde, et la troisième lecture « Tâches
# seules » dans le ••• des options. Les règles sont tenues par
# `test/integration/calendar_person_type_filters_test.rb` ; ici on regarde, et
# c'est la capture jointe à la PR.
class CalendarPersonTypeFiltersSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @other_one = users(:two)
    @other_one.update!(full_name: "Louis Berger")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @other_one.memberships.find_or_create_by!(hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    [ @user, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")

    event = Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                                   recordable: ScheduleEntry.new(starts_at: Date.current.noon, all_day: true),
                                   title: "Atelier taille douce")
    event.recordable.participants << @other_one
    task = Recording.compose!(bucket: @project, creator: @user, parent: list,
                               recordable: Todo.new(due_on: Date.current), title: "Commander les greffons")
    task.recordable.assignees << @other_one
  end

  test "le calendrier se filtre sur une personne nommée" do
    sign_in_as @user
    visit calendar_path(view: "calendar", show: "events_tasks", ancienne: 1)

    # 2026-10-28 — la liste se cherche : on tape le NOM DE FAMILLE, que le
    # libellé (le prénom) ne montre pas, et Entrée choisit.
    find("[data-testid=calendar-person-button]", wait: SERVER_WAIT).click
    find("[data-testid=calendar-person-search]").fill_in(with: "berger")
    within("[data-testid=calendar-person-list]") do
      assert_selector "button", text: "Louis"
      assert_no_selector "button", text: "Michael"
    end
    find("[data-testid=calendar-person-search]").send_keys(:enter)

    assert_selector "[data-testid=calendar-person-label]", text: "Louis"
    assert_selector "[data-testid=calendar-person-avatar]", visible: true

    assert_text "Atelier taille douce"
    assert_text "Commander les greffons"
    screenshot_fullpage("821-calendrier-filtre-par-personne")
  end
end
