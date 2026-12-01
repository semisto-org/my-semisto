require "application_system_test_case"

# #780 — « Qui participe » : UN SEUL sélecteur de personnes, dynamique et multiple.
#
# Ce banc PROUVE au navigateur ce qu'aucun test d'intégration ne peut prouver :
# que la liste se filtre à la frappe, que le clavier suffit à choisir, que les
# jetons s'accumulent, et qu'une adresse inconnue se propose à l'invitation.
# Le lot part ensuite pour de vrai, et les deux personnes apparaissent dans la
# liste des membres — c'est le geste complet, pas une capture d'écran.
class ProjectPeoplePickerTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @admin.memberships.where.not(hub_id: @hub.id).delete_all
    @project = Project.create!(hub: @hub, name: "Verger partagé", kind: "circle",
                               access: "invite_only", creator: @admin)
    @project.project_memberships.create!(user: @admin)

    # Trois candidats du hub, dont deux « Éric » pour éprouver le repli des
    # accents ET la distinction par l'email — exactement ce que les deux champs
    # séparés rendaient impossible.
    @eric = invite_candidate("Éric Renaux", "eric@example.com")
    @erica = invite_candidate("Erica Nova", "erica@example.com")
    @bertrand = invite_candidate("Bertrand Sol", "bertrand@example.com")
  end

  def invite_candidate(name, email)
    user = User.create!(full_name: name, email_address: email, password: "secret123")
    @hub.memberships.create!(user: user, role: "member")
    user
  end

  # Le panneau choisit au `mousedown` (et non au `click`) pour devancer le blur
  # du champ : on rejoue donc l'événement réel, plutôt qu'un `.click()` que le
  # contrôleur n'écoute pas.
  def pick_option(selector)
    page.execute_script("arguments[0].dispatchEvent(new MouseEvent('mousedown', { bubbles: true }))", find(selector))
  end

  def open_people_screen
    sign_in_as @admin
    visit project_people_path(@project)
    assert_selector "[data-testid='invite-people-input']"
  end

  test "le sélecteur filtre à la frappe, se pilote au clavier, et envoie le lot" do
    open_people_screen

    # Le secours sans JS a bien cédé la place au combobox une fois le JS actif.
    assert_no_selector "[data-testid='invite-fallback-people']", visible: true

    input = find("[data-testid='invite-people-input']")
    # « eric » sans accent doit trouver « Éric » : même repli que les autres écrans.
    input.send_keys("eric")
    assert_selector "[data-testid='invite-people-list'] [role='option']", count: 2
    assert_selector "[data-testid='invite-people-list']", text: "Éric"
    assert_selector "[data-testid='invite-people-list']", text: "eric@example.com"

    # Chaque candidat s'affiche en PERSONNE ENTIÈRE : c'est l'email qui distingue
    # les deux Éric, et il est là, en second rang.
    assert_selector "[data-testid='invite-people-list']", text: "erica@example.com"

    # Au clavier seul : ↓ pour descendre sur le second, Entrée pour choisir.
    input.send_keys(:arrow_down)
    input.send_keys(:enter)
    assert_selector "[data-testid='invite-token']", count: 1, text: "Erica"

    # Le sélecteur est MULTIPLE : on en choisit une seconde avant de valider.
    input.send_keys("bertrand")
    input.send_keys(:enter)
    assert_selector "[data-testid='invite-token']", count: 2

    screenshot_responsive("projecto-people-picker-tokens")

    # js_click : un clic synthétique headless se perd par intermittence sur ce
    # projet (cf. ApplicationSystemTestCase#js_click, qui vérifie d'abord que
    # l'élément reçoit bien les clics à cet endroit).
    js_click("[data-testid='invite-submit']")
    assert_selector "[data-testid='project-members']", text: "Erica"
    assert_selector "[data-testid='project-members']", text: "Bertrand Sol"
    assert @project.members.exists?(@erica.id), "la personne choisie au clavier entre dans le projet"
    assert @project.members.exists?(@bertrand.id)
  end

  test "une adresse inconnue se propose à l'invitation, et le retrait d'un jeton marche" do
    open_people_screen
    input = find("[data-testid='invite-people-input']")

    input.send_keys("nouvelle@exemple.org")
    assert_selector "[data-testid='invite-people-list'] [role='option']", count: 1
    assert_selector "[data-testid='invite-people-list']", text: "Inviter nouvelle@exemple.org"

    input.send_keys(:enter)
    assert_selector "[data-testid='invite-token']", count: 1, text: "nouvelle@exemple.org"

    # Retour arrière sur un champ vide retire le dernier jeton (parité clavier).
    input.send_keys(:backspace)
    assert_no_selector "[data-testid='invite-token']"

    # On le repose — à la SOURIS cette fois, l'autre moitié du contrat — puis on
    # envoie : le compte est créé et relié au projet. La capture est prise la
    # liste ouverte, avant le choix, pour montrer la proposition d'invitation.
    input.send_keys("nouvelle@exemple.org")
    assert_selector "[data-testid='invite-people-list'] [role='option']", count: 1
    screenshot_responsive("projecto-people-picker-invite-email")
    pick_option("[data-testid='invite-people-list'] [role='option']")
    assert_selector "[data-testid='invite-token']", count: 1

    js_click("[data-testid='invite-submit']")
    assert_selector "[data-testid='project-members']", text: "nouvelle@exemple.org"
    invited = User.find_by(email_address: "nouvelle@exemple.org")
    refute_nil invited, "l'adresse inconnue crée bien un compte"
    assert @project.members.exists?(invited.id)
  end

  # Le panneau ne doit pas déborder de l'écran d'un téléphone : la liste est
  # ancrée sous le champ et bornée, elle ne pousse pas la page en largeur.
  test "le sélecteur tient dans un écran de téléphone" do
    open_people_screen
    page.driver.browser.manage.window.resize_to(*MOBILE)
    find("[data-testid='invite-people-input']").send_keys("e")
    assert_selector "[data-testid='invite-people-list'] [role='option']"

    overflow = page.evaluate_script(
      "document.documentElement.scrollWidth - document.documentElement.clientWidth"
    ).to_i
    assert overflow <= 0, "le sélecteur déborde horizontalement de #{overflow}px sur mobile"
    screenshot_responsive("projecto-people-picker-mobile")
  ensure
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end
end
