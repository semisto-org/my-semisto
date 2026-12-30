require "application_system_test_case"

# ── LA BARRE DE L'ÉDITEUR RESTE À L'ÉCRAN (Michael, 2026-10-13) ──────────────
#
# « Avec Lexxy, n'est-il pas possible que la ligne d'outils reste visible même
# sur un éditeur qui prend plus d'une page de hauteur ? » Avant : la barre était
# en tête du cadre, dans le flux — on descendait dans un long message et il
# fallait remonter tout en haut pour mettre un mot en gras.
#
# Après : la barre colle sous l'en-tête de l'app tant que le cadre de l'éditeur
# est à l'écran (rich_editor.css, `--tn-entete-collante`), et repart avec le
# cadre quand on l'a dépassé. Mesuré desktop ET mobile : l'en-tête n'a pas la
# même hauteur partout, c'est justement ce qu'on vérifie.
class BarreEditeurCollanteTest < ApplicationSystemTestCase
  CHAMP = "lexxy-editor.tn-editor-field".freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.update!(full_name: "Michael Brasseur")
    # Session Academy : le composeur d'un projet ordinaire est celui de l'app React (#293) ; celui de la v1,
    # que ce banc mesure (barre collante de l'éditeur partagé), reste servi pour une session.
    @project = session_academy!(hub: @hub, user: @user, name: "Session jardin-forêt école")
    @project.install_tool!(kind: "message_board", creator: @user)
    @board = @project.tools.find_by(kind: "message_board").root_recording
  end

  test "la barre colle sous l'en-tête quand le texte dépasse l'écran, desktop et mobile" do
    sign_in_as @user
    visit new_message_board_message_path(@board)
    editeur_pret!(CHAMP)
    remplir_longuement!

    VUES_CAPTURE.each do |label, (width, height), dpr, mobile|
      emuler_viewport!(width, height, dpr: dpr, mobile: mobile)

      # Au milieu du texte : le haut du cadre est loin au-dessus de l'écran.
      measure = defiler_et_mesurer!(800)
      assert measure["cadreHaut"] < measure["enteteBas"] - 200,
        "#{label} : le haut du cadre devait être sorti de l'écran — #{measure}"
      assert_in_delta measure["enteteBas"], measure["barreHaut"], 1.5,
        "#{label} : la barre doit coller juste sous l'en-tête — #{measure}"

      capturer_lecran!("barre-editeur-collante-#{label}")

      # Le cadre dépassé : la barre repart avec lui, elle ne flotte pas sur la
      # suite du formulaire.
      finish = page.evaluate_script(<<~JS)
        (() => {
          const cadre = document.querySelector(".tn-editor")
          window.scrollTo(0, cadre.getBoundingClientRect().bottom + window.scrollY - 20)
          const barre = cadre.querySelector("lexxy-toolbar")
          return { barreBas: barre.getBoundingClientRect().bottom,
                   cadreBas: cadre.getBoundingClientRect().bottom }
        })()
      JS
      assert finish["barreBas"] <= finish["cadreBas"] + 0.5,
        "#{label} : la barre ne doit pas déborder sous son cadre — #{finish}"
    end
  ensure
    rendre_la_fenetre_au_desktop!
  end

  test "en haut de page, la barre reste à sa place, en tête du cadre" do
    sign_in_as @user
    visit new_message_board_message_path(@board)
    editeur_pret!(CHAMP)

    measure = defiler_et_mesurer!(nil)
    assert_in_delta measure["cadreHaut"] + 1, measure["barreHaut"], 1.5,
      "sans défilement, rien ne bouge — #{measure}"
  end

  private

  # L'écran tel qu'il est, défilé : pas `capturer_cadre!`, dont la capture
  # au-delà du viewport recompose la page sur toute sa hauteur — et un élément
  # `sticky` n'y colle plus à rien.
  def capturer_lecran!(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    image = page.driver.browser.execute_cdp("Page.captureScreenshot", format: "png")
    File.binwrite(dir.join("#{name}.png"), Base64.decode64(image["data"]))
  end

  # Trente paragraphes : plusieurs écrans, desktop comme mobile.
  def remplir_longuement!
    html = (1..30).map { |i| "<p>Paragraphe #{i} — la strate arbustive du jardin-forêt, " \
                             "ses groseilliers, ses cassissiers et ses argousiers.</p>" }.join
    page.execute_script("document.querySelector(arguments[0]).value = arguments[1]", CHAMP, html)
    assert_eventually(true) do
      page.evaluate_script("document.querySelector('.tn-editor').getBoundingClientRect().height > 1500")
    end
  end

  # `decalage` : distance défilée sous le haut du cadre (nil = pas de défilement).
  def defiler_et_mesurer!(offset)
    page.evaluate_script(<<~JS, offset)
      (() => {
        const cadre = document.querySelector(".tn-editor")
        const decalage = arguments[0]
        if (decalage !== null) window.scrollTo(0, cadre.getBoundingClientRect().top + window.scrollY + decalage)
        const entete = document.querySelector("header[data-tn-entete]")
        return {
          scrollY: window.scrollY,
          enteteBas: entete ? entete.getBoundingClientRect().bottom : 0,
          cadreHaut: cadre.getBoundingClientRect().top,
          barreHaut: cadre.querySelector("lexxy-toolbar").getBoundingClientRect().top
        }
      })()
    JS
  end
end
