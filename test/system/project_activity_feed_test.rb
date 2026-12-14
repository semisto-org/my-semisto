require "application_system_test_case"

# ISC-908 (#1038) — LE FIL D'ACTIVITÉ SOUS LES OUTILS DE LA PAGE DU PROJET.
#
# Ce banc est le seul qui puisse prouver deux choses : que le CADRE PARESSEUX se
# remplit quand il approche de l'écran (aucun test d'intégration ne peut observer
# le déclenchement), et qu'à 390 px rien ne déborde. Les captures jointes à la PR
# sortent d'ici.
class ProjectActivityFeedTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @taches = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    @coffre = @project.install_tool!(kind: "vault", name: "Coffre", creator: @user).root_recording

    # 130 événements : la première tranche s'arrête à 100, la suite en ramène 30.
    # Répartis sur deux journées, pour que la frontière tombe DANS une journée.
    base = Time.current.change(hour: 14)
    poser = lambda do |cible, moments|
      Event.insert_all(
        moments.map do |moment|
          { action: "created", actor_id: @user.id, bucket_id: @project.id,
            target_type: "Recording", target_id: cible.id, details: {},
            created_at: moment, updated_at: moment }
        end
      )
    end
    poser.call(@board, Array.new(130) { |i| base - (i * 6).minutes })
    # Deux journées plus anciennes, et les TROUS entre elles : c'est ce qui fait
    # apparaître les marqueurs de silence et prouve, à la capture, que la page du
    # projet rend bien la vue par journées et non une liste plate.
    poser.call(@taches, Array.new(3) { |i| base - 4.days - (i * 20).minutes })
    poser.call(@coffre, Array.new(2) { |i| base - 12.days - (i * 35).minutes })
  end

  test "le fil du projet arrive sous les onglets, et sa suite se charge en descendant" do
    sign_in_as @user
    visit project_path(@project, ancienne: 1)

    # Les ONGLETS d'abord : c'est par eux qu'on va dans un outil, et le fil ne
    # doit pas les faire attendre.
    assert_selector "[data-testid=project-tabs]"

    # Le cadre paresseux se remplit quand on descend.
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    assert_selector "[data-testid=project-activity]"
    # 2026-10-28 — l'onglet ouvre sur l'essentiel ; le fil est derrière « Voir tout le fil ».
    find("[data-testid=digest-feed-link]").click
    assert_selector "[data-testid=activity-day]", minimum: 1
    assert_selector "[data-testid=activity-wrapup]", minimum: 1

    # La TRANCHE SUIVANTE, ramenée par curseur dans son propre cadre paresseux.
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    assert_no_selector "[data-testid=activity-loading]"
    assert_no_text I18n.t("ui.activity_loading_more")

    # Les marqueurs de SILENCE, portés par la vue partagée : c'est le signe que
    # le fil du projet est bien la vue par journées, pas une liste plate.
    assert_selector "[data-testid=activity-silence]", minimum: 1
    assert_selector "[data-testid=activity-day]", minimum: 3

    screenshot_fullpage("1038-fil-activite-projet")
  end

  test "à 390 px, le fil ne déborde pas de l'écran" do
    sign_in_as @user
    page.driver.browser.manage.window.resize_to(390, 844)
    visit project_path(@project, ancienne: 1)
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    find("[data-testid=digest-feed-link]").click
    assert_selector "[data-testid=activity-day]", minimum: 1

    # Le débordement HORIZONTAL est le défaut classique d'un fil posé dans une
    # page qui ne l'attendait pas : on le mesure, on ne le regarde pas.
    largeur = page.evaluate_script("document.documentElement.scrollWidth")
    fenetre = page.evaluate_script("document.documentElement.clientWidth")
    assert_operator largeur, :<=, fenetre + 1,
      "le fil déborde horizontalement à 390 px (scrollWidth #{largeur} > clientWidth #{fenetre})"

    # La capture jointe à la PR : 390 px de large, cadrée SUR LE FIL. Pas de
    # pleine page ici — à 390 px la page fait plus de 2 400 px de haut, et la
    # fenêtre agrandie d'autant rend une image tronquée (mesuré). Ce qu'on vient
    # regarder, c'est le fil : on l'amène en haut de l'écran.
    page.driver.browser.manage.window.resize_to(390, 1000)
    page.execute_script("document.querySelector('[data-testid=project-activity]').scrollIntoView({block: 'start'}); window.scrollBy(0, -90)")
    FileUtils.mkdir_p(Rails.root.join("tmp", "screenshots"))
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "1038-fil-activite-projet-390.png").to_s)
  ensure
    page.driver.browser.manage.window.resize_to(*ApplicationSystemTestCase::DESKTOP)
  end
end
