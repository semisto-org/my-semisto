require "application_system_test_case"

# Phase 6b.1 (ISC-242) — Academio, la lentille de SAISON : un membre granté voit la
# liste des activités (projets kind: academy) et la frise de leurs séances. Layout « interface »,
# libellés FR.
#
# ISC-840 (epic #1013) — la fiche a quitté la lentille : cliquer une activité mène
# à la page de son outil « Formation », dans le projet (shell Projecto). Ce test
# suit ce clic jusqu'au bout, c'est la preuve du parcours « Academio → un clic →
# tout se passe dans le projet ».
class AcademioActivitiesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Grant sur le hub que Tenancy choisit par défaut (robuste quel que soit l'ordre).
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @training = @activity.participant_list_root(creator: @user) # l'outil « Formation »
    schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10),
                                                     ends_at: 3.days.from_now.change(hour: 12),
                                                     location: "Serre"),
                       title: "Session — Taille des fruitiers")
  end

  test "the Academio shell lists activities, their planning, and an activity card" do
    sign_in_as @user

    # 2026-10-28 — la racine Academio ouvre « Activités » : la frise de la
    # saison en tête, puis les sessions.
    visit academio_root_path
    assert_current_path academio_activities_path
    # Le h1 reste « Academy » (retour terrain du 2026-10-05).
    assert_selector "h1", text: "Academy"
    assert_selector "[data-testid=academio-tab-activities][aria-current=page]"
    assert_selector "[data-testid=academio-frise] [data-testid=saison-frise-row]", text: "Formation taille douce"
    assert_selector "[data-testid=activity-row]", minimum: 1
    assert_text "Formation taille douce"
    screenshot_responsive("academio-activites")

    # Un clic sur l'activité SORT de la lentille et entre dans la session, sur
    # son Aperçu (refonte, étape 6) — depuis la v2, l'Aperçu de l'app React.
    visit academio_activities_path
    ligne = find("[data-testid=activity-row]", text: "Formation taille douce")
    assert_equal "/app/academy/sessions/#{@training.id}/apercu", URI(ligne[:href]).path
    visit participant_list_overview_path(@training)
    # Refonte, étape 6 — le h1 de la page Formation est le nom de la session.
    assert_selector "h1", text: @activity.name
    # 2026-10-28 — aucune barre ne ramène au projet : la session reste dans Academy.
    assert_no_selector "[data-testid=perma-crumbs]"
    assert_text "Session — Taille des fruitiers"
    screenshot_responsive("formation-outil-depuis-academio")
  end

  # Retour terrain du 2026-10-05 (Mohammad) : changer d'onglet donnait
  # l'impression de quitter la page. Le h1 ne bouge plus, l'URL change (lien
  # direct conservé), et la position de défilement survit au clic.
  test "changer d'onglet garde le tableau de bord : même titre, même défilement" do
    sign_in_as @user
    page.current_window.resize_to(1280, 600)
    visit academio_activities_path
    assert_selector "h1", text: "Academy"

    # Assez de hauteur pour défiler, quel que soit le contenu de la page.
    page.execute_script("document.querySelector('main').style.minHeight = '3000px'")
    page.execute_script("window.scrollTo(0, 120)")
    scrolled = page.evaluate_script("window.scrollY")
    assert_operator scrolled, :>, 0

    find("[data-testid=academio-tab-contacts]").click
    assert_selector "[data-testid=academio-subtab-participants][aria-current=page]"
    assert_current_path academio_participants_path
    assert_selector "h1", text: "Academy"
    # La page est plus courte que 120 px + viewport ? On n'exige que
    # « pas remis à zéro » quand la page le permet.
    max = page.evaluate_script("document.documentElement.scrollHeight - window.innerHeight")
    if max.positive?
      attendu = [ scrolled, max ].min
      Timeout.timeout(5) { sleep 0.05 until page.evaluate_script("window.scrollY") == attendu } rescue nil
      assert_equal attendu, page.evaluate_script("window.scrollY")
    end

    # Et le bouton de création est là, dans la lentille.
    visit academio_activities_path
    assert_selector "[data-testid=new-activity]", text: I18n.t("academio.new_session")
  end
end
