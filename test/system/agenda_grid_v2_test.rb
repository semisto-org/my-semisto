require "application_system_test_case"

# #381 : la vue Semaine de l'Agenda React en grille horaire. Ce qui ne se prouve qu'au navigateur : l'événement est
# posé à son heure de Bruxelles (la grille commence à 8 h, une heure fait 3 rem), deux événements simultanés se
# partagent la colonne, et sous md la semaine reste une liste par jour.
class AgendaGridV2SystemTest < ApplicationSystemTestCase
  setup do
    @me = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    @agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    @monday = Date.current.beginning_of_week(:monday)
    @wednesday = @monday + 2
  end

  def event(title, start:, finish:, **attrs)
    entry = ScheduleEntry.new(starts_at: @wednesday.in_time_zone.change(hour: start), ends_at: @wednesday.in_time_zone.change(hour: finish), **attrs)
    Recording.compose!(bucket: @project, creator: @me, parent: @agenda, title: title, recordable: entry)
  end

  test "sur grand écran, chaque événement est à son heure et deux événements simultanés se partagent la colonne" do
    event("Taille des fruitiers", start: 10, finish: 12, location: "Les 4 Sources")
    event("Atelier greffe", start: 11, finish: 13)
    sign_in_as @me
    visit "/app/agenda?view=week&date=#{@wednesday.iso8601}"

    within("[data-testid=agenda-grille-semaine]") do
      size = find("a[aria-label^='Taille des fruitiers, ']")
      assert_match(/\ATaille des fruitiers, mercredi \d+ \p{L}+, 10:00 à 12:00, Les 4 Sources/, size["aria-label"])
      block = size.find(:xpath, "ancestor::li[1]")
      assert_equal "6rem", block[:style][/top: ([\d.]+rem)/, 1]
      assert_equal "50%", block[:style][/width: ([\d.]+%)/, 1]
      registry = find("a[aria-label^='Atelier greffe']").find(:xpath, "ancestor::li[1]")
      assert_equal "50%", registry[:style][/left: ([\d.]+%)/, 1]
      assert_includes size[:href], "/open/recording/"
    end
  end

  test "sous md, la semaine reste une liste par jour" do
    event("Taille des fruitiers", start: 10, finish: 12)
    sign_in_as @me
    on_mobile do
      visit "/app/agenda?view=week&date=#{@wednesday.iso8601}"
      assert_selector "section[aria-label]", text: "Taille des fruitiers"
      assert_no_selector "[data-testid=agenda-grille-semaine]"
    end
  end

  test "un clic ouvre le panneau de l'événement sans quitter la semaine, Échap le referme" do
    event("Taille des fruitiers", start: 10, finish: 12, location: "Les 4 Sources")
    sign_in_as @me
    visit "/app/agenda?view=week&date=#{@wednesday.iso8601}"

    find("a[aria-label^='Taille des fruitiers, ']").click
    within("dialog[open]") do
      assert_selector "h2", text: "Taille des fruitiers"
      assert_text "Verger"
      assert_text "Les 4 Sources"
      assert_selector "a", text: "Voir le détail"
    end
    assert_current_path(%r{\A/app/agenda})
    find("dialog[open]").send_keys(:escape)
    assert_no_selector "dialog[open]"
  end
end
