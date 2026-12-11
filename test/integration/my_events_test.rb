require "test_helper"

# ISC-57 — "Mes événements" : le panneau de la My Bar. La page complète a été
# supprimée le 2026-10-28 (Michael) : elle faisait doublon avec la vue Agenda du
# calendrier, et `/my/events` mène désormais à `/calendar`.
class MyEventsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project  = Project.create!(hub: @hub, name: "Cursus", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  def add_event(title:, starts_at:, ends_at: nil, all_day: false, location: nil, participants: [ @user ])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day, location: location),
                             title: title)
    participants.each { |u| rec.recordable.participants << u }
    rec
  end

  # #995 — le panneau « Agenda » de la My Bar ne parle plus des
  # séances d'une activité annulée : l'utilisateur y reste participant, mais la
  # séance n'a plus lieu.
  test "les séances d'une activité annulée disparaissent du panneau « Agenda »" do
    add_event(title: "Atelier maintenu", starts_at: 2.days.from_now)
    cancelled = Project.create!(hub: @hub, name: "Cursus annulé", kind: "academy",
                               academy_status: "cancelled", creator: @user)
    cancelled.project_memberships.create!(user: @user)
    schedule = cancelled.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    rec = Recording.compose!(bucket: cancelled, creator: @user, parent: schedule,
                             recordable: ScheduleEntry.new(starts_at: 2.days.from_now), title: "Atelier annulé")
    rec.recordable.participants << @user

    get my_events_tray_path
    assert_response :success
    assert_match "Atelier maintenu", response.body
    assert_no_match(/Atelier annulé/, response.body)
  end

  # Michael 2026-10-28 — dans le panneau « Agenda », l'événement du jour se lit
  # « Auj. 09:00 » ; les autres gardent leur date. Le jour est celui de
  # Bruxelles : 00 h 30 le lendemain (23 h 30 UTC) n'est PAS aujourd'hui.
  test "panneau Agenda : « Auj. » pour un événement du jour, la date sinon" do
    travel_to Time.find_zone("Europe/Brussels").local(2026, 10, 28, 7, 50) do
      bxl = Time.find_zone("Europe/Brussels")
      add_event(title: "Coordination Academy", starts_at: bxl.local(2026, 10, 28, 9, 0))
      add_event(title: "Juste après minuit", starts_at: bxl.local(2026, 10, 29, 0, 30))
      add_event(title: "Journée chantier", starts_at: bxl.local(2026, 10, 28, 0, 0), all_day: true)

      get my_events_tray_path
      assert_response :success
      assert_includes response.body, "Auj. 09:00"
      assert_includes response.body, "29 oct. 00:30"
      assert_no_match(/28 oct\./, response.body)
      assert_select "[data-testid=tray-row]", text: /\AJournée chantier Cursus Auj\.\z/
    end
  end

  # Michael 2026-11-11 — l'événement du jour déjà terminé reste dans le
  # panneau, mais grisé avec « Terminé » ; celui qui n'est pas fini ne bouge pas.
  test "panneau Agenda : l'événement du jour terminé reste, marqué passé" do
    bxl = Time.find_zone("Europe/Brussels")
    travel_to bxl.local(2026, 11, 11, 12, 30) do
      add_event(title: "Coordination Academy", starts_at: bxl.local(2026, 11, 11, 9, 0), ends_at: bxl.local(2026, 11, 11, 12, 0))
      add_event(title: "Rencontre dessinateur", starts_at: bxl.local(2026, 11, 11, 14, 0), ends_at: bxl.local(2026, 11, 11, 15, 0))
      add_event(title: "Café sans fin", starts_at: bxl.local(2026, 11, 11, 11, 0))
      add_event(title: "Journée chantier", starts_at: bxl.local(2026, 11, 11, 0, 0), all_day: true)

      get my_events_tray_path
      assert_response :success
      assert_select "[data-testid=tray-row][data-past]", 2
      assert_select "[data-testid=tray-row][data-past]", text: /Coordination Academy.*Auj\. 09:00.*Terminé/m
      assert_select "[data-testid=tray-row][data-past]", text: /Café sans fin/
      assert_select "[data-testid=tray-row]:not([data-past])", text: /Rencontre dessinateur/
      assert_select "[data-testid=tray-row]:not([data-past])", text: /Journée chantier/
    end
  end

  test "My Bar ouvre « Mes événements » en panneau ancré" do
    # Parité Basecamp (2026-08-01) : leur « My Events » n'est pas un lien mais un
    # panneau qui s'ouvre au-dessus de la barre ; la page complète est derrière
    # « Voir tout », dans le panneau.
    get root_path(ancienne: 1)
    assert_select "[data-testid=tray-events] turbo-frame#tray-events"

    get my_events_tray_path
    assert_select "[data-testid=tray-see-all][href=?]", "/calendar?view=agenda"
  end

  # 2026-10-28 (Michael) — l'ancienne page « Mes événements » faisait doublon
  # avec la vue Agenda du calendrier : son adresse mène au calendrier, et
  # l'entrée « Calendrier » de la barre latérale aussi.
  test "/my/events mène au calendrier, que la barre latérale ouvre directement" do
    get "/my/events"
    assert_redirected_to "/calendar"
    follow_redirect!
    assert_redirected_to "/app/agenda?vue=mois"

    get calendar_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cadre-agenda][href=?]", "/app/agenda"
  end
end
