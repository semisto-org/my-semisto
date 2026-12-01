require "application_system_test_case"

# La fiche d'une personne, AU NAVIGATEUR (2026-10-06). Ce que l'intégration ne
# peut pas prouver : que le clic sur une @mention ouvre le panneau sans quitter
# le fil, qu'il tient dans la fenêtre, qu'Échap le referme, que « Envoyer un
# ping » mène à la conversation, et qu'au téléphone c'est une feuille en bas.
class PersonCardSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(first_name: "Michael", last_name: "Brasseur", timezone: "Brussels")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")

    @autre = User.create!(email_address: "mohammad-carte@terranova.test", password: "password-carte-1234",
                          first_name: "Mohammad", last_name: "Nouri", timezone: "Brussels",
                          away_from: Date.current - 1, away_until: Date.current + 6,
                          away_message: "En formation à Liège, de retour lundi.")
    Membership.create!(user: @autre, hub: @hub, role: "member")

    @projet = Project.create!(hub: @hub, name: "Jardin-forêt d'Erpent", kind: "circle", creator: @user)
    [ @user, @autre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
    @salon.recordable.lines.create!(creator: @autre, rich_body: "<div>La liste des plants est prête pour samedi.</div>")
    @salon.recordable.lines.create!(creator: @user, rich_body: "<div>Merci @Mohammad Nouri, je regarde ce soir.</div>")
  end

  test "cliquer une @mention ouvre la fiche sans quitter le fil, Échap la referme" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    wait_for_stimulus("person-card")

    find("a[data-testid=mention-link]", text: "@Mohammad Nouri").click
    assert_selector "[data-testid=person-card-popover] [data-testid=person-card-name]", text: "Mohammad Nouri"
    assert_equal messagerie_salon_path(@salon), current_path, "le fil ne doit pas être quitté"
    assert_selector "[data-testid=person-card-away]", text: "En formation"
    assert_selector "[data-testid=person-card-ping]"

    dans_la_fenetre = page.evaluate_script(<<~JS)
      (() => {
        const r = document.querySelector("[data-testid=person-card]").getBoundingClientRect()
        return r.top >= 0 && r.left >= 0 && r.bottom <= innerHeight && r.right <= innerWidth
      })()
    JS
    assert dans_la_fenetre, "la fiche doit tenir dans la fenêtre"
    capturer("fiche-personne-desktop")

    find("body").send_keys(:escape)
    assert_no_selector "[data-testid=person-card-popover]"
  end

  test "survoler un nom ouvre la fiche, la quitter la referme, un clic l'épingle" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    wait_for_stimulus("person-card")

    nom = first("a[data-testid=person-card-link][href='#{person_card_path(@autre)}']")
    # Le fil se cale en bas au chargement : on survole une fois qu'il ne bouge plus.
    page.evaluate_script("new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
    nom.hover
    assert_selector "[data-testid=person-card-popover] [data-testid=person-card-name]", text: "Mohammad Nouri"
    assert_selector "[data-testid=person-card-ping]", text: "Envoyer un message"
    capturer("fiche-personne-survol-desktop")

    # Du nom vers la fiche : elle reste ouverte.
    find("[data-testid=person-card-ping]").hover
    sleep 0.5
    assert_selector "[data-testid=person-card-popover]"

    # Ailleurs : elle se referme seule.
    page.driver.browser.action.move_to_location(5, 5).perform
    assert_no_selector "[data-testid=person-card-popover]"

    # Survol puis clic dans la fiche : épinglée, elle survit à la sortie de la souris.
    nom.hover
    assert_selector "[data-testid=person-card-popover]"
    find("[data-testid=person-card-name]").click
    page.driver.browser.action.move_to_location(5, 5).perform
    sleep 0.6
    assert_selector "[data-testid=person-card-popover]"
    assert_equal messagerie_salon_path(@salon), current_path
    find("body").send_keys(:escape)
    assert_no_selector "[data-testid=person-card-popover]"
  end

  test "ma propre fiche, puis « Envoyer un message » depuis celle d'une autre personne" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    wait_for_stimulus("person-card")

    first("a[data-testid=person-card-avatar][href='#{person_card_path(@user)}']").click
    assert_selector "[data-testid=person-card-edit]", text: "Modifier mon profil"
    assert_no_selector "[data-testid=person-card-ping]"
    capturer("fiche-personne-moi-desktop")
    find("body").send_keys(:escape)
    assert_no_selector "[data-testid=person-card-popover]"

    first("a[data-testid=person-card-link][href='#{person_card_path(@autre)}']").click
    assert_selector "[data-testid=person-card-name]", text: "Mohammad Nouri"
    find("[data-testid=person-card-ping]").click
    assert_current_path %r{/messaging/pings/\d+}, wait: ATTENTE_SERVEUR
  end

  test "au téléphone, la fiche est une feuille en bas d'écran" do
    sign_in_as @user
    en_mobile do
      visit messagerie_salon_path(@salon)
      wait_for_stimulus("person-card")
      find("a[data-testid=mention-link]", text: "@Mohammad Nouri").click
      assert_selector "[data-testid=person-card-popover] [data-testid=person-card]"
      bas = page.evaluate_script(<<~JS)
        (() => {
          const r = document.querySelector("[data-testid=person-card]").getBoundingClientRect()
          return { bas: innerHeight - r.bottom, gauche: r.left, droite: innerWidth - r.right }
        })()
      JS
      assert_operator bas["bas"], :<, 40, "la feuille est posée en bas"
      assert_operator bas["gauche"], :>=, 0
      assert_operator bas["droite"], :>=, 0
      capturer("fiche-personne-mobile")
    end
  end

  private

  def capturer(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{nom}.png").to_s)
  end
end
