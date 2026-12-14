require "application_system_test_case"

# #1032 — au navigateur : « Ce que j'ai confié » annonce ce qu'il montre, et le
# dépliant des terminées s'ouvre et se referme sous les doigts.
#
# L'oracle du mobile n'est PAS la capture : une fenêtre qu'on croit à 390 px et
# qui ne l'est pas rend une image parfaitement rassurante. On mesure donc la
# largeur réelle puis le débordement (`scrollX` après un `scrollTo` latéral),
# et le test rougit si la fenêtre n'a pas suivi.
class MyAssigned1032SystemTest < ApplicationSystemTestCase
  MOBILE_390 = [ 390, 844 ].freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    @mailys = membre("mailys-1032@terranova.test", "Maïlys Vanloo")
    @louis = membre("louis-1032@terranova.test", "Louis Grosjean")

    @hub.ensure_default_poles!
    @cursus = projet("Cursus 2026-2027", @hub.poles.find { |p| p.canonical_key == "academy" })
    @jardin = projet("Jardin Dupont", @hub.poles.find { |p| p.canonical_key == "design_lab" })
    @it = projet("Cercle IT", nil)

    confier(@cursus, "Chantier de septembre", "Relire le programme du module 3", @mailys, due: Date.current + 3)
    confier(@cursus, "Chantier de septembre", "Réserver la salle de Namur", @louis, due: Date.current - 2)
    confier(@jardin, "Relevé de terrain", "Photographier la haie nord", @mailys, due: Date.current + 9)
    confier(@it, "Infrastructure", "Migrer le DNS vers Cloudflare", @louis)
    carte(@jardin, "Commander le grillage de protection", @louis)

    confier(@cursus, "Chantier de septembre", "Envoyer les convocations", @mailys).recordable.complete!(by: @mailys)
    confier(@jardin, "Relevé de terrain", "Commander les piquets", @louis).recordable.complete!(by: @louis)
  end

  test "le dépliant des terminées s'ouvre et se referme, et la page tient à 390 px" do
    sign_in_as @user
    visit my_assigned_tasks_path(ancienne: 1)
    assert_selector "[data-testid=assigned-scope]", wait: 10

    # Ce qui reste : cinq lignes, et pas une terminée à l'écran.
    assert_selector "[data-testid=assigned-task]", count: 5
    assert_no_selector "[data-testid=assigned-completed]"
    capture("1032-apres-replie")

    js_click "[data-testid=assigned-show-completed]"
    assert_selector "[data-testid=assigned-completed]", wait: 10
    assert_selector "[data-testid=assigned-task-completed]", count: 2
    assert_selector "[data-testid=assigned-task-completed-at]", count: 2
    capture("1032-apres-deplie")

    js_click "[data-testid=assigned-hide-completed]"
    assert_no_selector "[data-testid=assigned-completed]", wait: 10
    assert_selector "[data-testid=assigned-task]", count: 5
  end

  test "l'onglet ne déborde pas horizontalement à 390 px, déplié compris" do
    sign_in_as @user
    visit my_assigned_tasks_path(ancienne: 1, completed: "1")
    assert_selector "[data-testid=assigned-completed]", wait: 10

    en_mobile do |largeur|
      assert_equal 390, largeur, "l'émulation CDP a bien pris (resize_window, lui, ment)"
      assert_selector "[data-testid=assigned-task-place]"
      deborde = page.evaluate_script(
        "document.documentElement.scrollWidth > document.documentElement.clientWidth + 1"
      )
      assert_not deborde, "l'onglet déborde horizontalement à 390 px"
      page.execute_script("window.scrollTo(200, 0)")
      assert_equal 0, page.evaluate_script("window.scrollX")
    end
  end

  private

  def membre(email, nom)
    u = User.create!(email_address: email, password: "password-1032-abcd", full_name: nom)
    Membership.create!(user: u, hub: @hub, role: "member")
    u
  end

  def projet(nom, pole)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user, pole: pole)
    [ @user, @mailys, @louis ].each { |u| p.project_memberships.find_or_create_by!(user: u) }
    p
  end

  def confier(projet, liste_titre, titre, personne, due: nil)
    todoset = projet.tools.find_by(kind: "todoset")&.root_recording ||
              projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = todoset.children.detect { |c| c.recordable_type == "Todolist" && c.title == liste_titre } ||
            Recording.compose!(bucket: projet, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: liste_titre)
    rec = Recording.compose!(bucket: projet, creator: @user, parent: liste,
                             recordable: Todo.new(due_on: due), title: titre)
    TodoAssignment.create!(todo: rec.recordable, user: personne, assigner: @user)
    rec
  end

  def carte(projet, titre, personne)
    tableau = projet.install_tool!(kind: "card_table", name: "Chantiers 2026", creator: @user).root_recording
    colonne = tableau.children.detect { |c| c.recordable_type == "CardColumn" }
    rec = Recording.compose!(bucket: projet, creator: @user, parent: colonne,
                             recordable: Card.new, title: titre)
    CardAssignment.create!(card: rec.recordable, user: personne, assigner: @user)
    rec
  end

  # Capture pleine hauteur, desktop puis mobile 390 px — celles jointes à la PR.
  # Le mobile passe par l'émulation CDP, pas par `resize_to` : une capture prise
  # dans une fenêtre qu'on croit à 390 px sans qu'elle y soit est rassurante et
  # fausse.
  def capture(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    hauteur = -> { page.evaluate_script("Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)").to_i }

    page.driver.browser.manage.window.resize_to(*ApplicationSystemTestCase::DESKTOP)
    page.driver.browser.manage.window.resize_to(ApplicationSystemTestCase::DESKTOP[0], hauteur.call + 120)
    page.execute_script("window.scrollTo(0, 0)")
    page.save_screenshot(dir.join("#{nom}-desktop.png").to_s)
    page.driver.browser.manage.window.resize_to(*ApplicationSystemTestCase::DESKTOP)

    # #1358 — UNE SEULE POSE, ET C'EST CELLE DU SOCLE.
    #
    # Il y en avait deux : la première posait la largeur pour que la page se
    # recompose, la seconde rouvrait le viewport sur toute la hauteur du
    # document pour une capture d'un seul tenant. Deux poses enchaînées sans
    # attendre, c'est deux fois la course de #1347 — et la hauteur mesurée entre
    # les deux pouvait être celle de la mise en page d'AVANT.
    #
    # `en_mobile` pose une fois, attend l'événement `resize`, et `capturer_cadre!`
    # fait le reste : le viewport RESTE à 390 × 844 (donc la mise en page reste
    # celle d'un téléphone) et Chrome compose l'image au-delà du cadre visible.
    # C'est exactement ce que `screenshot_fullpage` fait dans le socle depuis
    # #1215, pour la même raison.
    en_mobile(largeur: MOBILE_390[0], hauteur: MOBILE_390[1]) do |viewport|
      page.execute_script("window.scrollTo(0, 0)")
      capturer_cadre!(
        dir.join("#{nom}-mobile390.png").to_s,
        { "x" => 0, "y" => 0, "width" => viewport, "height" => [ hauteur.call + 60, MOBILE_390[1] ].max }
      )
    end
  end
end
