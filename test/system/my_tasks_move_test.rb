require "application_system_test_case"

# 2026-10-28 — « Mes tâches », par le geste RÉEL dans la popup :
#   1. le formulaire de création replié ne laisse AUCUN blanc sous les onglets
#      (Michael, capture à l'appui : un grand vide réservé au formulaire masqué) ;
#   2. déplacer une tâche vers une autre liste, et ranger un rappel dans un
#      projet, sans quitter la popup (Mohammad, par Michael).
class MyTasksMoveSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub

    @verger = projet!("Verger nord")
    set = @verger.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @semis = liste!(@verger, set, "Semis")
    @pepiniere = projet!("Pépinière")
    set2 = @pepiniere.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @rempotage = liste!(@pepiniere, set2, "Rempotage")

    @tache = TodoComposer.add!(@semis, creator: @user,
                                       attrs: { title: "Commander les graines", assignee_ids: [ @user.id ] })
    @rappel = PersonalReminder.create!(user: @user, hub: @hub, title: "Appeler le pépiniériste")
    sign_in_as @user
  end

  def projet!(nom)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user)
    p.project_memberships.create!(user: @user)
    p
  end

  def liste!(projet, set, titre)
    Recording.compose!(bucket: projet, creator: @user, parent: set, recordable: Todolist.new, title: titre)
  end

  # 2026-10-30 — le menu se cherche : il s'ouvre déjà déplié, la recherche prête.
  def choisir_destination(recherche, liste)
    find("[data-testid=task-move-search]", visible: true).fill_in(with: recherche)
    find("[data-testid=task-move-list] button", text: liste, exact_text: true).click
    assert_selector "[data-testid=task-move-button]", text: liste
  end

  def ouvrir_popup
    visit calendar_path(ancienne: 1)
    find("[data-testid=tray-toggle-tasks]").click
    assert_selector "[data-testid=my-tasks-popup]", visible: true
    wait_for_stimulus("disclosure")
  end

  test "replié, le formulaire « Nouvelle tâche » ne laisse aucun blanc ; ouvert, il reprend sa place" do
    ouvrir_popup
    hauteur = -> { page.evaluate_script("document.querySelector('#quick-task').getBoundingClientRect().height").round }
    attendre_en_base!("le formulaire replié occupe encore de la place") { hauteur.call.zero? }
    screenshot_desktop("1-popup-sans-blanc")

    find("[data-testid=quick-task-open]").click
    assert_selector "[data-testid=quick-task-title]", visible: true
    attendre_en_base!("le formulaire ouvert n'a pas repris sa place") { hauteur.call > 80 }
  end

  test "déplacer une tâche vers une liste d'un autre projet, puis ranger un rappel, sans quitter la popup" do
    ouvrir_popup
    depart = current_path

    within("[data-testid=my-task]", text: "Commander les graines") { find("[data-testid=task-move-open]").click }
    assert_selector "[data-testid=task-move-form]", visible: true
    choisir_destination("pepini", "Rempotage")
    screenshot_desktop("2-deplacer-une-tache")
    find("[data-testid=task-move-submit]").click

    assert_selector "[data-testid=task-moved]", text: "Tâche déplacée vers « Pépinière › Rempotage »"
    assert_selector "[data-testid=my-tasks-sublist]", text: "Rempotage"
    assert_selector "[data-testid=my-tasks-popup]", visible: true
    assert_equal @rempotage, @tache.reload.parent
    screenshot_desktop("3-tache-deplacee")

    within("[data-testid=my-reminder]", text: "Appeler le pépiniériste") { find("[data-testid=task-move-open]").click }
    assert_selector "[data-testid=task-move-form]", visible: true
    choisir_destination("semis", "Semis")
    screenshot_desktop("4-ranger-un-rappel")
    find("[data-testid=task-move-submit]").click

    assert_selector "[data-testid=task-moved]", text: "Rappel rangé dans « Verger nord › Semis »"
    assert_no_selector "[data-testid=my-reminder]"
    assert_selector "[data-testid=my-task]", text: "Appeler le pépiniériste"
    screenshot_desktop("5-rappel-range")
    assert_equal depart, current_path
  end

  # 2026-10-30 (Michael) — « quand on clique sur une des icônes pour déplacer une
  # tâche, le scroll remonte en haut du panneau ». La frame intérieure se recharge
  # à chaque geste : `frame-scroll` garde la position, puis amène le formulaire
  # dans la vue.
  test "ouvrir « Déplacer » sur une tâche du bas garde la position du panneau" do
    12.times { |i| TodoComposer.add!(@semis, creator: @user, attrs: { title: "Semer la planche #{i + 1}", assignee_ids: [ @user.id ] }) }
    ouvrir_popup
    defile = -> { page.evaluate_script("document.querySelector('[data-testid=my-tasks-popup]').scrollTop").to_i }
    derniere = all("[data-testid=my-task]").last
    page.execute_script("arguments[0].scrollIntoView({ block: 'end' })", derniere)
    avant = defile.call
    assert_operator avant, :>, 100, "le panneau devait défiler pour atteindre la dernière tâche"

    within(derniere) { find("[data-testid=task-move-open]").click }
    assert_selector "[data-testid=task-move-search]", visible: true
    attendre_en_base!("le panneau est remonté en haut") { defile.call >= avant }
    dans_la_vue = <<~JS
      (() => { const d = document.querySelector('[data-testid=my-tasks-popup]').getBoundingClientRect();
               const f = document.querySelector('[data-testid=task-move]').getBoundingClientRect();
               return f.top >= d.top && f.bottom <= d.bottom + 1 })()
    JS
    attendre_en_base!("le formulaire « Déplacer » n'est pas dans la vue") { page.evaluate_script(dans_la_vue) }
  end

  private

  # Le projet ne demande que la vue large (instructions du projet).
  def screenshot_desktop(nom)
    dir = Rails.root.join("tmp", "screenshots", "mes-taches-deplacer")
    FileUtils.mkdir_p(dir)
    page.driver.browser.manage.window.resize_to(*DESKTOP)
    page.save_screenshot(dir.join("#{nom}-desktop.png").to_s)
  end
end
