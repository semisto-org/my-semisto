require "application_system_test_case"

# #381 : la vue Semaine de l'Agenda React en grille horaire. Ce qui ne se prouve qu'au navigateur : l'événement est
# posé à son heure de Bruxelles (la grille commence à 8 h, une heure fait 3 rem), deux événements simultanés se
# partagent la colonne, et sous md la semaine reste une liste par jour.
class AgendaGrilleV2SystemTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    @lundi = Date.current.beginning_of_week(:monday)
    @mercredi = @lundi + 2
  end

  def evenement(titre, debut:, fin:, **attrs)
    entry = ScheduleEntry.new(starts_at: @mercredi.in_time_zone.change(hour: debut), ends_at: @mercredi.in_time_zone.change(hour: fin), **attrs)
    Recording.compose!(bucket: @projet, creator: @moi, parent: @agenda, title: titre, recordable: entry)
  end

  test "sur grand écran, chaque événement est à son heure et deux événements simultanés se partagent la colonne" do
    evenement("Taille des fruitiers", debut: 10, fin: 12, location: "Les 4 Sources")
    evenement("Atelier greffe", debut: 11, fin: 13)
    sign_in_as @moi
    visit "/app/agenda?view=semaine&date=#{@mercredi.iso8601}"

    within("[data-testid=agenda-grille-semaine]") do
      taille = find("a[aria-label^='Taille des fruitiers, ']")
      assert_match(/\ATaille des fruitiers, mercredi \d+ \p{L}+, 10:00 à 12:00, Les 4 Sources/, taille["aria-label"])
      bloc = taille.find(:xpath, "ancestor::li[1]")
      assert_equal "6rem", bloc[:style][/top: ([\d.]+rem)/, 1]
      assert_equal "50%", bloc[:style][/width: ([\d.]+%)/, 1]
      greffe = find("a[aria-label^='Atelier greffe']").find(:xpath, "ancestor::li[1]")
      assert_equal "50%", greffe[:style][/left: ([\d.]+%)/, 1]
      assert_includes taille[:href], "/open/recording/"
    end
  end

  test "sous md, la semaine reste une liste par jour" do
    evenement("Taille des fruitiers", debut: 10, fin: 12)
    sign_in_as @moi
    en_mobile do
      visit "/app/agenda?view=semaine&date=#{@mercredi.iso8601}"
      assert_selector "section[aria-label]", text: "Taille des fruitiers"
      assert_no_selector "[data-testid=agenda-grille-semaine]"
    end
  end

  test "un clic ouvre le panneau de l'événement sans quitter la semaine, Échap le referme" do
    evenement("Taille des fruitiers", debut: 10, fin: 12, location: "Les 4 Sources")
    sign_in_as @moi
    visit "/app/agenda?view=semaine&date=#{@mercredi.iso8601}"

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
