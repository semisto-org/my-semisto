require "application_system_test_case"

# #1179 (ISC-1120/1124/1125/1129) — CE QUE SEUL UN NAVIGATEUR PEUT TRANCHER.
#
#   1. La carte entière ouvre la fiche, et le Turbo Frame de la modale se
#      REMPLIT — l'intégration prouve que l'endpoint rend, pas que le clic y va.
#   2. « Modifier » bascule le même frame sur le formulaire partagé, et la
#      soumission rafraîchit la fiche ET la carte SANS recharger la page. Le
#      « sans recharger » se prouve en marquant la page avant le geste : si le
#      document a été remplacé, la marque a disparu.
#   3. À 390 px, le bloc des porteurs ne déborde pas et la modale tient dans
#      l'écran. Une grille en `minmax(280px, 1fr)` tient sur le papier ; un
#      e-mail long, lui, se mesure.
class ConceptionHolderCardsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @design = Project.create!(hub: @hub, name: "Jardin de Beauvechain", kind: "design",
                              creator: @user, access: "all_access")
    @design.project_memberships.create!(user: @user)

    member = Member.create!(email: "porteuse@example.com", name: "Camille Dupont", locale: "fr",
                            last_seen_at: Time.zone.local(2026, 9, 3, 9, 0))
    @contact = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Dupont",
                                     email: "camille.dupont@example.com", phone: "0470 11 22 33",
                                     region: "Namur", member: member)
    @holder = ProjectHolder.create!(project: @design, contact: @contact, primary: true, position: 0)

    # Un second porteur SANS compte ni coordonnées : c'est lui qui prouve que
    # l'absence est dite, et lui qui fait deux colonnes dans la grille.
    @sans_rien = ProjectHolder.create!(
      project: @design, position: 1,
      contact: @hub.contacts.create!(kind: "person", first_name: "Bernard", last_name: "Dewalle")
    )
  end

  def ouvrir_la_conception!
    sign_in_as @user
    visit project_conception_path(@design)
    assert_selector "[data-testid=holder-card-#{@holder.id}]"
  end

  test "la carte porte les coordonnées, et le clic ouvre la fiche du porteur" do
    ouvrir_la_conception!

    assert_selector "[data-testid=holder-email-#{@holder.id}] a[href='mailto:camille.dupont@example.com']"
    assert_selector "[data-testid=holder-phone-#{@holder.id}] a[href='tel:0470112233']"
    assert_selector "[data-testid=holder-freshness-seen-#{@holder.id}]", text: "3 septembre 2026"
    # L'absence est DITE, jamais une ligne vide.
    assert_selector "[data-testid=holder-email-#{@sans_rien.id}]", text: I18n.t("conceptio.holders.no_email")
    assert_selector "[data-testid=holder-freshness-no-account-#{@sans_rien.id}]"

    # La grille SEULE d'abord — c'est la capture qui montre ce que #1179 change.
    page.execute_script("document.querySelector('[data-testid=holders]').scrollIntoView({block: 'center'})")
    screenshot_responsive("1179-cartes-porteurs")

    js_click("[data-testid=holder-open-#{@holder.id}]")
    assert_selector "dialog[data-testid=holder-contact-modal][open]"
    assert_selector "[data-testid=holder-contact-name]", text: "Camille DUPONT"
    assert_selector "[data-testid=holder-contact-region]", text: "Namur"

    screenshot_responsive("1179-fiche-porteur")
  end

  test "la fiche s'édite depuis la conception, et la carte suit sans rechargement" do
    ouvrir_la_conception!
    js_click("[data-testid=holder-open-#{@holder.id}]")
    assert_selector "dialog[data-testid=holder-contact-modal][open]"

    # La marque du « sans rechargement » : un rechargement de document l'emporte.
    page.execute_script("window.__tn1179 = 'vivant'")

    js_click("[data-testid=holder-contact-edit]")
    assert_selector "[data-testid=holder-contact-form]"
    fill_in "contact_email", with: "camille.corrigee@example.com"
    js_click("[data-testid=holder-contact-form] input[type=submit]")

    # La fiche revient, sur la valeur corrigée…
    assert_selector "dialog[data-testid=holder-contact-modal][open]"
    assert_selector "[data-testid=holder-contact-email] a[href='mailto:camille.corrigee@example.com']"
    # …et la carte, dessous, porte la même.
    assert_selector "[data-testid=holder-email-#{@holder.id}] a[href='mailto:camille.corrigee@example.com']"
    assert_equal "vivant", page.evaluate_script("window.__tn1179"),
                 "la page a été rechargée : le rafraîchissement Turbo n'a pas eu lieu"

    attendre_en_base!("la correction n'a pas atterri") { @contact.reload.email == "camille.corrigee@example.com" }
  end

  test "ISC-1129 : à 390 px, le bloc des porteurs ne déborde pas et la modale tient dans l'écran" do
    # Un e-mail long est le cas qui casse une grille à colonne fixe.
    @contact.update!(email: "camille.dupont-de-beauvechain-en-condroz@une-organisation-tres-longue.example.com")
    ouvrir_la_conception!

    en_mobile do |width|
      assert_equal 390, width, "l'émulation n'a pas pris : la mesure ne vaudrait rien"
      assert_selector "[data-testid=holder-cards]"

      statement = page.evaluate_script(<<~JS)
        (() => {
          const bloc = document.querySelector('[data-testid=holders]')
          return {
            blocScroll: Math.ceil(bloc.scrollWidth),
            blocClient: Math.ceil(bloc.clientWidth),
            docScroll: Math.ceil(document.documentElement.scrollWidth),
            viewport: Math.ceil(document.documentElement.clientWidth)
          }
        })()
      JS
      assert_operator statement["blocScroll"], :<=, statement["blocClient"] + 1,
                      "le bloc des porteurs déborde de #{statement["blocScroll"] - statement["blocClient"]} px à 390 px"
      assert_operator statement["docScroll"], :<=, statement["viewport"] + 1,
                      "les cartes poussent le document à 390 px"

      page.execute_script("document.querySelector('[data-testid=holders]').scrollIntoView({block: 'center'})")
      page.save_screenshot(Rails.root.join("tmp", "screenshots", "1179-cartes-390.png").to_s)

      js_click("[data-testid=holder-open-#{@holder.id}]")
      assert_selector "dialog[data-testid=holder-contact-modal][open]"
      modal = page.evaluate_script(<<~JS)
        (() => {
          const r = document.querySelector('dialog[data-testid=holder-contact-modal]').getBoundingClientRect()
          return { gauche: Math.floor(r.left), droite: Math.ceil(r.right),
                   viewport: Math.ceil(document.documentElement.clientWidth),
                   docScroll: Math.ceil(document.documentElement.scrollWidth) }
        })()
      JS
      assert_operator modal["gauche"], :>=, 0, "la modale sort à gauche de l'écran"
      assert_operator modal["droite"], :<=, modal["viewport"] + 1, "la modale sort à droite de l'écran"
      assert_operator modal["docScroll"], :<=, modal["viewport"] + 1, "la modale pousse le document"

      page.save_screenshot(Rails.root.join("tmp", "screenshots", "1179-fiche-390.png").to_s)
    end
  end
end
