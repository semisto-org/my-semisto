require "application_system_test_case"

# #1269 — LA MY BAR NE DÉBORDE PLUS DE L'ÉCRAN, TIROIR FERMÉ COMME OUVERT.
#
# ── CE QUI ÉTAIT CASSÉ, ET CE QUE LA MESURE A DIT ───────────────────────────
#
# À 390 px (`MOBILE`, l'iPhone de référence du dépôt), toute page portant la
# My Bar sortait de l'écran. Le balayage `getBoundingClientRect()` de tous les
# nœuds du document, le 2026-09-18 sur `uploads#show`, nommait DEUX causes
# indépendantes — l'issue n'en soupçonnait qu'une :
#
#   1. LA RANGÉE D'ICÔNES ÉTAIT TROP LARGE. Neuf cibles (l'avatar, puis huit
#      boutons de 34 px) = 300 px de contenu ; avec `gap-4`, il fallait
#      300 + 8 × 16 = 428 px pour les 358 px disponibles entre les marges. Les
#      deux dernières sortaient : `my-bar-pings` à `right: 394`, le tiroir
#      « Mes heures » à `left: 410`. Pas cosmétique : ce tiroir était
#      INATTEIGNABLE AU DOIGT, et Capybara lui-même ne le trouvait plus.
#
#   2. LA BARRE HÉRITAIT DU DÉBORDEMENT DE LA PAGE. `fixed inset-x-0` se résout
#      sur le bloc conteneur initial, que Chrome élargit à la largeur de
#      DÉFILEMENT du document dès que la page déborde — 401 px pour un écran de
#      390. La barre suivait, la rangée `mx-auto` suivait, et le panneau d'un
#      tiroir ouvert (`absolute inset-x-0` sur cette rangée) sortait de l'écran
#      par la droite sans qu'aucune de ses propres classes n'ait tort. C'est ce
#      que `max-width: 100vw` sur `.tn-my-bar` solde : `vw` reste la mesure de
#      l'écran quand `%` ne l'est plus.
#
#   3. Et la cause des 11 px que l'issue mettait sur le dos de la My Bar n'était
#      NI l'une NI l'autre : c'était `input#upload_file`, le champ de fichier de
#      « Remplacer par une nouvelle version », large de 340 px par son contenu et
#      incapable de rétrécir (`left: 61`, `right: 401`). Borné par `max-w-full`.
#
# ── POURQUOI CE BANC MESURE LA MY BAR ET PAS SEULEMENT LE DOCUMENT ──────────
#
# `scrollWidth <= clientWidth` est l'oracle que l'issue demande, et il est vrai
# — mais il ne suffirait pas à GELER le défaut : un élément `fixed` ne contribue
# PAS au débordement du document. Mesuré : sur la page d'un projet, la rangée
# sortait jusqu'à `right: 444` pendant que `scrollWidth` annonçait sagement 390.
# Un banc qui n'aurait regardé que le document serait resté vert tout du long.
# Ce banc mesure donc les DEUX : le document, et chaque descendant de la barre.
#
# ── #1347 — ET POURQUOI CE BANC A MENTI UNE FOIS SUR TROIS ──────────────────
#
# Ce fichier a accusé une PR innocente : « la page déborde de 277 px à 390 px »,
# rouge ou vert selon l'ordre de ses quatre tests (rouge sous `--seed 21549`,
# vert sous `--seed 8453`). LE PRODUIT NE DÉBORDAIT PAS. Relevé du 2026-09-21
# sur cette page même, viewport posé puis LAISSÉ RETOMBER deux secondes :
# `clientWidth` 390 · `scrollWidth` 390 · nœud le plus à droite à 390.
#
# Ce qui traversait les tests n'était ni un tiroir resté ouvert (les cinq
# `details` étaient fermés à l'instant de l'échec) ni une préférence : c'était
# le NAVIGATEUR EN PLEIN MILIEU D'UN CHANGEMENT DE TAILLE. Blink pose le
# viewport de MISE EN PAGE dès le `setDeviceMetricsOverride` et POSTE le
# redimensionnement du widget ; entre les deux, la page répond « je fais
# 390 px » (`clientWidth`) en exposant encore les mesures de l'ancienne largeur
# (`scrollWidth` et `innerWidth` à 667, puis 705 selon ce que le test précédent
# avait laissé). Le banc lisait la nouvelle et l'ancienne dans la même phrase.
# Cinq cents millisecondes plus tard, sans un geste, tout retombait à 390.
#
# La cause est retirée là où elle vit — `emuler_viewport!` attend désormais le
# `resize` que le renderer dispatche APRÈS avoir appliqué la taille, et
# `rendre_la_fenetre_au_desktop!` ne rend plus la main au test suivant en plein
# redimensionnement. Rien n'a bougé ici : les cinq oracles de #1269 sont
# intacts, aux mêmes seuils.
class MyBarOverflow1269Test < ApplicationSystemTestCase
  # 1 px de tolérance : une largeur fractionnaire arrondie par le moteur de
  # rendu ne doit pas faire rougir un banc de débordement.
  TOLERANCE = 1

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @image = attach_upload("avatar.png", "image/png")
  end

  # ISC — critères 1, 2 et 4 de #1269, sur la page même où le défaut a été
  # mesuré : celle d'un fichier du coffre.
  test "à 390 px la page d'un fichier ne déborde pas et la My Bar tient dans l'écran" do
    sign_in_as @user
    visit upload_path(@image, ancienne: 1)
    assert_selector "[data-testid=upload-replace]", wait: ATTENTE_SERVEUR

    en_mobile do |largeur|
      assert_equal 390, largeur, "l'émulation CDP a bien pris (resize_window, lui, ment)"

      mesures = mesurer_la_page
      assert_operator mesures["scrollWidth"], :<=, mesures["clientWidth"] + TOLERANCE,
                      "la page déborde de #{mesures['scrollWidth'] - mesures['clientWidth']} px " \
                      "à #{largeur} px — coupables : #{mesures['coupables'].inspect}"

      page.execute_script("window.scrollTo(200, 0)")
      assert_equal 0, page.evaluate_script("window.scrollX").to_i,
                   "l'écran glisse latéralement sous le doigt alors que rien ne le justifie"

      assert_empty debordements_de_la_barre,
                   "la My Bar sort de l'écran, tiroir FERMÉ"
    end
  end

  # ISC — critère 3 : le panneau d'un tiroir OUVERT tient dans [0, 390], mesuré
  # et pas seulement regardé.
  test "à 390 px le panneau d'un tiroir ouvert tient entièrement dans l'écran" do
    sign_in_as @user
    visit upload_path(@image, ancienne: 1)
    assert_selector "[data-testid=tray-toggle-timesheets]", wait: ATTENTE_SERVEUR

    en_mobile do |largeur|
      # Le tiroir est DÉSIGNABLE au doigt — c'est déjà une mesure : avant #1269
      # il vivait à `left: 410`, hors de l'écran, et Capybara ne le trouvait pas.
      ouvrir_le_tiroir_des_heures
      cadre = rectangle("[data-testid=tray-panel-timesheets]")
      assert_operator cadre["left"], :>=, -TOLERANCE,
                      "le panneau sort par la gauche (left: #{cadre['left']})"
      assert_operator cadre["right"], :<=, largeur + TOLERANCE,
                      "le panneau sort par la droite (right: #{cadre['right']} pour #{largeur} px d'écran)"
      assert_operator cadre["width"], :>, 200,
                      "un panneau qui tient dans l'écran en se réduisant à la largeur de son onglet " \
                      "ne serait pas une correction (width: #{cadre['width']})"

      assert_empty debordements_de_la_barre,
                   "la My Bar sort de l'écran, tiroir OUVERT"
    end
  end

  # ISC — critère 5, revu le 2026-10-28 : au bureau, le pointage n'est plus un
  # panneau ancré sous son onglet mais une MODALE CENTRÉE (Michael : « le
  # formulaire de timesheet est tout serré… transforme-le en modale centrale »).
  # La garde reste celle du bureau : le panneau tient dans l'écran, et il est
  # centré, plus large que les 320 px d'avant.
  test "au bureau le pointage s'ouvre en modale centrée" do
    sign_in_as @user
    visit upload_path(@image, ancienne: 1)

    ouvrir_le_tiroir_des_heures
    assert_selector "[data-testid=tray-panel-timesheets]:modal", wait: ATTENTE_SERVEUR
    panneau = rectangle("[data-testid=tray-panel-timesheets]")
    ecran   = page.evaluate_script("document.documentElement.clientWidth").to_i

    assert_in_delta 512, panneau["width"], 2,
                    "au bureau la modale vaut 32 rem, pas les 320 px du panneau ancré"
    assert_in_delta ecran - panneau["right"], panneau["left"], 2,
                    "la modale doit être centrée dans l'écran"
  end

  # LES CAPTURES DE LA PR — bureau 1440 et téléphone 390, tiroir fermé puis
  # ouvert, comme #1269 les demande. Un test à part : `screenshot_responsive`
  # déplace le viewport, et le faire au milieu d'un `en_mobile` mesurerait une
  # chose en photographiant l'autre.
  test "captures — la My Bar, tiroir fermé puis ouvert" do
    sign_in_as @user
    visit upload_path(@image, ancienne: 1)
    assert_selector "[data-testid=tray-toggle-timesheets]", wait: ATTENTE_SERVEUR

    screenshot_responsive "1269-my-bar-tiroir-ferme"
    ouvrir_le_tiroir_des_heures
    screenshot_responsive "1269-my-bar-tiroir-ouvert"
  end

  private
    # LE VRAI CLIC D'ABORD — c'est lui qui prouve que l'onglet est atteignable au
    # doigt, et avant #1269 il ne l'était pas : à `left: 410` sur un écran de
    # 390, Capybara répondait « Unable to find visible css ». Le repli
    # `details.open = true` est celui de `my_bar_trays_test` (#696, clic perdu
    # sous charge de batterie) : il ne doit jamais masquer le premier, d'où
    # l'assertion de position qui le précède.
    def ouvrir_le_tiroir_des_heures
      onglet = rectangle("[data-testid=tray-toggle-timesheets]")
      ecran = page.evaluate_script("document.documentElement.clientWidth").to_i
      assert_operator onglet["right"], :<=, ecran + TOLERANCE,
                      "l'onglet « Mes heures » est hors de l'écran (right: #{onglet['right']}) — " \
                      "il n'y a pas de doigt qui l'atteigne"

      find("[data-testid=tray-toggle-timesheets]").click
      unless has_selector?("[data-testid=tray-timesheets][open]", wait: ATTENTE_SERVEUR)
        page.execute_script(
          "const d = document.querySelector('[data-testid=tray-timesheets]'); if (d && !d.open) d.open = true")
      end
      assert_selector "[data-testid=tray-timesheets][open]", wait: ATTENTE_SERVEUR
    end

    def attach_upload(filename, content_type)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files", filename)),
                                       filename: filename, content_type: content_type)
      recording
    end

    # Le document, et — s'il déborde — QUI le fait déborder. Un banc qui se
    # contente de « 401 > 390 » laisse la personne suivante refaire le balayage.
    def mesurer_la_page
      page.evaluate_script(<<~JS)
        (() => {
          const racine = document.documentElement
          const limite = racine.clientWidth
          const coupables = []
          document.querySelectorAll('*').forEach((noeud) => {
            const r = noeud.getBoundingClientRect()
            if (r.width === 0 && r.height === 0) return
            if (r.right <= limite + #{TOLERANCE}) return
            if (noeud.children.length > 0) return
            const nom = noeud.dataset.testid || noeud.id ||
                        String(noeud.className.baseVal ?? noeud.className).split(' ')[0] ||
                        noeud.tagName.toLowerCase()
            coupables.push(nom + ' [' + Math.round(r.left) + ', ' + Math.round(r.right) + ']')
          })
          return { clientWidth: limite, scrollWidth: racine.scrollWidth, coupables: coupables.slice(0, 12) }
        })()
      JS
    end

    def rectangle(selecteur)
      page.evaluate_script(<<~JS)
        (() => {
          const r = document.querySelector('#{selecteur}').getBoundingClientRect()
          return { left: Math.round(r.left), right: Math.round(r.right), width: Math.round(r.width) }
        })()
      JS
    end

    # Le balayage de diagnostic de l'issue, réduit à la My Bar et gardé : il
    # NOMME le coupable au lieu de dire « ça déborde ». Un `data-testid` ou, à
    # défaut, la première classe utilitaire suffit à retrouver la ligne fautive.
    def debordements_de_la_barre
      page.evaluate_script(<<~JS)
        (() => {
          const limite = document.documentElement.clientWidth
          const barre = document.querySelector('.tn-my-bar')
          if (!barre) return ['pas de My Bar sur cette page']
          const fautifs = []
          ;[barre, ...barre.querySelectorAll('*')].forEach((noeud) => {
            const r = noeud.getBoundingClientRect()
            if (r.width === 0 && r.height === 0) return
            if (r.right <= limite + #{TOLERANCE} && r.left >= -#{TOLERANCE}) return
            const nom = noeud.dataset.testid ||
                        String(noeud.className.baseVal ?? noeud.className).split(' ')[0] ||
                        noeud.tagName.toLowerCase()
            fautifs.push(nom + ' [' + Math.round(r.left) + ', ' + Math.round(r.right) + ']')
          })
          return fautifs
        })()
      JS
    end
end
