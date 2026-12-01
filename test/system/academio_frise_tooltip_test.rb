require "application_system_test_case"

# 2026-10-28 (Michael) — la frise de la page Activités parle au survol : un bloc
# montre l'essentiel de sa séance pour le coordinateur, une bande de congés le
# nom de sa période ; le nom d'une ligne mène à la page du type d'activité.
class AcademioFriseTooltipTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @type = @hub.training_types.create!(name: "Formation pro", color: "#22C55E")
    lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    anna = @hub.contacts.create!(first_name: "Anna", last_name: "Formatrice", kind: "person")
    @day = (Date.current.beginning_of_month >> 2) + 9
    @session = Project.create!(hub: @hub, name: "Concepteur·rice 2027", kind: "academy", creator: @user,
                               training_type: @type, training_location: lieu, max_participants: 14,
                               facilitator_ids: [ anna.id ])
    @session.project_memberships.create!(user: @user)
    @session.participant_list_root(creator: @user)
    schedule = @session.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: @session, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 9),
                                                     ends_at: @day.in_time_zone.change(hour: 17)),
                       title: "Module 1")
    Recording.compose!(bucket: @session, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: (@day + 32).in_time_zone, all_day: true),
                       title: "Module 2")
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day + 30, ends_on: @day + 44, label: "Vacances de printemps")
  end

  test "survoler un bloc, puis un congé, montre leur infobulle ; le nom de ligne mène au type" do
    sign_in_as @user
    visit academio_activities_path

    find("[data-testid=saison-frise-block]", text: "Module 1").hover
    within("[data-testid=academio-frise] [role=tooltip]") do
      assert_text "Concepteur·rice 2027"
      assert_text "Ferme d'Ahinvaux"
      assert_text "Anna"
      assert_text "0 / 14"
      assert_text "9:00–17:00"
    end
    capture("1-infobulle-seance")

    find("[data-testid=saison-frise-block]", text: "Module 2").hover
    assert_selector "[data-testid=academio-frise] [role=tooltip]", text: "Congés scolaires : Vacances de printemps"
    capture("2-infobulle-conflit")

    find("[data-testid=saison-frise-holiday]").hover
    assert_selector "[data-testid=academio-frise] [role=tooltip]", text: "Vacances de printemps"
    capture("3-infobulle-conges")

    find("h1").hover
    assert_no_selector "[data-testid=academio-frise] [role=tooltip]", visible: true

    click_link "Formation pro"
    assert_current_path academio_activity_path(@type)
  end

  private

  # Les captures pour le fil (FRISE_CAPTURES=dossier) ; sans la variable, rien.
  def capture(name)
    return if (dir = ENV["FRISE_CAPTURES"]).blank?

    FileUtils.mkdir_p(dir)
    page.save_screenshot(File.join(dir, "#{name}-desktop.png"))
  end
end
