require "application_system_test_case"

# La fin d'un événement suit son début (Michael, 2026-11-27 : « la plupart des
# événements sont sur la même journée »). À la création, la fin se pose le jour
# du début, une heure après ; déplacer le début déplace la fin en gardant la
# durée ; une heure de fin saisie sans date prend le jour du début.
class ScheduleEndFollowsStartTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  def set_field(name, value)
    page.execute_script(<<~JS, name, value)
      const input = document.querySelector(`[name="${arguments[0]}"]`)
      input.value = arguments[1]
      input.dispatchEvent(new Event("change", { bubbles: true }))
    JS
  end

  def value_of(name) = find_field(name, disabled: :all, visible: :all).value

  test "a new event ends one hour after it starts, the same day, and follows the start" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, date: "2026-12-03", ancienne: 1)
    assert_selector "[data-testid=schedule-entry-form]"

    assert_equal "2026-12-03", value_of("schedule_entry[ends_at_date]")
    assert_equal "10:00", value_of("schedule_entry[ends_at_time]")

    set_field "schedule_entry[starts_at_time]", "14:30"
    assert_equal "15:30", value_of("schedule_entry[ends_at_time]")

    # La durée choisie voyage avec le début.
    set_field "schedule_entry[ends_at_time]", "17:00"
    set_field "schedule_entry[starts_at_date]", "2026-12-10"
    assert_equal "2026-12-10", value_of("schedule_entry[ends_at_date]")
    assert_equal "17:00", value_of("schedule_entry[ends_at_time]")

    fill_in "schedule_entry[title]", with: "Atelier greffe"
    click_on I18n.t("ui.ajouter_l_evenement")
    # L'enregistrement finit sur l'Agenda React (l'adresse v1 du calendrier du projet y redirige) : c'est le signal que la
    # requête est terminée ; ce que le formulaire a enregistré se lit en base.
    assert_current_path(%r{\A/app/agenda}, wait: ATTENTE_SERVEUR)
    entry = ScheduleEntry.order(:id).last
    assert_equal Time.zone.parse("2026-12-10 14:30"), entry.starts_at
    assert_equal Time.zone.parse("2026-12-10 17:00"), entry.ends_at
  end

  test "the end date hides while the event fits in one day, like Google Calendar" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, date: "2026-12-03", ancienne: 1)
    assert_no_field "schedule_entry[ends_at_date]"
    assert_field "schedule_entry[ends_at_time]"

    # Une fin qui passe minuit montre la date de fin.
    set_field "schedule_entry[starts_at_time]", "23:30"
    assert_field "schedule_entry[ends_at_date]", with: "2026-12-04"
    set_field "schedule_entry[starts_at_time]", "09:00"
    assert_no_field "schedule_entry[ends_at_date]"

    # « Sur plusieurs jours » la révèle pour de bon.
    find("[data-testid=multi-day-toggle]").click
    set_field "schedule_entry[ends_at_date]", "2026-12-05"
    assert_field "schedule_entry[ends_at_date]", with: "2026-12-05"
    assert_no_selector "[data-testid=multi-day-toggle]"

    # Toute la journée, sur un seul jour : tout le champ Fin se replie.
    set_field "schedule_entry[ends_at_date]", "2026-12-03"
    visit new_schedule_schedule_entry_path(@schedule, date: "2026-12-03", ancienne: 1)
    check I18n.t("ui.cal_all_day")
    assert_no_text I18n.t("ui.cal_ends_at")
    assert_selector "[data-testid=multi-day-toggle]"
  end

  test "an end time typed without a date takes the start day" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, date: "2026-12-03", ancienne: 1)
    set_field "schedule_entry[ends_at_date]", ""
    set_field "schedule_entry[ends_at_time]", "12:00"
    assert_equal "2026-12-03", value_of("schedule_entry[ends_at_date]")
  end
end
