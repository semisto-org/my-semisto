require "application_system_test_case"
require "vips"

# #1055 (ISC-942→944) — LE VOILE DU PAD « MES NOTES ».
#
# Michael, 2026-09-02 : « Lorsqu'on affiche cet éditeur de notes, je veux que le
# background de l'app soit rendu sombre, afin que le focus de l'utilisateur se
# fasse sur cet élément. La "My Bar" doit toujours être bien visible (pas de
# background sombre par-dessus). »
#
# CE BANC MESURE DES PIXELS, ET C'EST LE POINT. Une capture d'écran ne prouve pas
# un assombrissement : elle le montre à qui la regarde, et personne ne la regarde
# quand elle passe. Un `getComputedStyle` ne le prouve pas non plus — il rend la
# valeur DÉCLARÉE d'un calque, pas la couleur COMPOSÉE que l'œil reçoit, et c'est
# précisément la composition (opacité, empilement, `backdrop-filter` de la barre)
# qui pouvait se tromper ici. On lit donc la couleur RENDUE, au pixel, dans la
# capture du navigateur : en un point de la page et en un point de la My Bar,
# pad ouvert puis pad fermé, aux deux largeurs.
class MyBarNotesVeilTest < ApplicationSystemTestCase
  # Le point de page doit PERDRE au moins un quart de sa luminance : le voile
  # maison (loam-950 à 44 %) en retire ~40 % sur le canvas clair. Un seuil à 25 %
  # laisse la marge d'un fond plus sombre sans laisser passer « rien du tout ».
  CHUTE_MINIMALE = 0.25
  # La My Bar, elle, ne bouge pas. Deux points de tolérance par canal absorbent
  # l'arrondi de composition du `backdrop-filter`, rien de plus.
  TOLERANCE_BARRE = 2

  setup do
    @user = users(:one)
  end

  test "ISC-942/943 — ouvrir le pad assombrit la page, la My Bar reste claire (1440)" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    mesurer_les_deux_etats!("1440")
  end

  test "ISC-942/943 — ouvrir le pad assombrit la page, la My Bar reste claire (390)" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    # #1358 — `en_mobile` remplace la pose locale : même 390 × 844, mais la
    # barrière du socle (attente du `resize`) et le retour au bureau en
    # `ensure`. La lecture de pixels reste juste au dPR du socle (2) : l'échelle
    # est DÉDUITE de la capture (`pixels.width / innerWidth`), jamais supposée.
    en_mobile { mesurer_les_deux_etats!("390") }
  end

  test "ISC-944 — un panneau ancré ordinaire n'assombrit rien" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    reference = couleur_du_point(*point_de_page_par_defaut)

    ouvrir_le_tiroir! "[data-testid=tray-events]"
    assert_selector "[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR
    assert_eventually 0.0 do
      page.evaluate_script("parseFloat(getComputedStyle(document.querySelector('[data-testid=my-bar-veil]')).opacity)")
    end

    apres = couleur_du_point(*point_de_page_par_defaut)
    assert_equal reference, apres,
      "ouvrir « Mes événements » — un panneau de 320 px — ne doit rien assombrir : " \
      "noter deux heures de pointage ou jeter un œil à ses tâches ne justifie pas d'éteindre l'écran"
  end

  test "les trois chemins de fermeture retirent le voile" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    # 1. Second clic sur l'onglet.
    ouvrir_le_pad!
    js_click "[data-testid=tray-toggle-notes]"
    assert_voile_retire "après un second clic sur l'onglet"

    # 2. Échap.
    ouvrir_le_pad!
    page.driver.browser.action.send_keys(:escape).perform
    assert_voile_retire "après Échap"

    # 3. Clic à l'extérieur — c'est-à-dire SUR le voile, qui couvre tout ce qui
    #    n'est ni le pad ni la barre. Sans ce chemin, le geste naturel pour
    #    sortir d'un mode d'écriture atterrirait sur un calque muet.
    ouvrir_le_pad!
    cliquer_le_voile!
    assert_voile_retire "après un clic sur le voile"
  end

  private
    def ouvrir_le_pad!
      ouvrir_le_tiroir! "[data-testid=tray-notes]"
      assert_selector "[data-testid=notes-pad]", wait: ATTENTE_SERVEUR
      assert_eventually 1.0 do
        page.evaluate_script("parseFloat(getComputedStyle(document.querySelector('[data-testid=my-bar-veil]')).opacity)")
      end
    end

    # Le clic « à l'extérieur », joué là où une personne le ferait : sur la page
    # assombrie, AU-DESSUS du panneau. Pas `js_click`, dont le garde vise le
    # CENTRE de l'élément — et le centre d'un voile plein écran tombe derrière le
    # pad, où le clic n'appartient plus au voile. Le garde est donc réécrit ici
    # pour ce cas précis : on exige que ce point-là soit bien servi par le voile
    # avant de cliquer, sans quoi le test ne prouverait rien.
    def cliquer_le_voile!
      resultat = page.evaluate_script(<<~JS)
        (() => {
          const panneau = document.querySelector("[data-testid=tray-panel-notes]").getBoundingClientRect()
          const x = Math.round(window.innerWidth / 2)
          const y = Math.max(2, Math.round(panneau.top / 2))
          const el = document.elementFromPoint(x, y)
          if (!el) return "rien ne reçoit ce clic"
          if (!el.closest("[data-testid=my-bar-veil]")) return "ce n'est pas le voile : " + el.tagName.toLowerCase()
          el.click()
          return "ok"
        })()
      JS
      assert_equal "ok", resultat
    end

    def assert_voile_retire(quand)
      assert_no_selector "[data-testid=tray-notes][open]", wait: ATTENTE_SERVEUR
      opacite = nil
      assert_eventually 0.0 do
        opacite = page.evaluate_script("parseFloat(getComputedStyle(document.querySelector('[data-testid=my-bar-veil]')).opacity)")
      end
      assert_equal 0.0, opacite, "le voile survit #{quand} — l'application resterait éteinte"
    end

    # Le cœur du banc : ouvrir, mesurer, fermer, re-mesurer, aux MÊMES points.
    def mesurer_les_deux_etats!(largeur)
      ouvrir_le_pad!

      points = page.evaluate_script(<<~JS)
        (() => {
          const barre = document.querySelector(".tn-my-bar").getBoundingClientRect()
          const entete = document.querySelector("header").getBoundingClientRect()
          const panneau = document.querySelector("[data-testid=tray-panel-notes]").getBoundingClientRect()
          return {
            // Un point de PAGE : entre le bas de l'en-tête et le haut du panneau
            // (le seul dégagement garanti à 390 px, où le panneau prend toute la
            // largeur de la barre), et collé au bord GAUCHE — là où il n'y a ni
            // texte ni pastille à aucune des deux largeurs. On mesure un FOND,
            // pas le bord antialiasé d'un glyphe.
            page: [ 4, Math.round((entete.bottom + panneau.top) / 2) ],
            // Un point d'EN-TÊTE. Il compte à part : le voile hérite du contexte
            // d'empilement de la barre (`z-20`) tandis que l'en-tête est
            // `sticky z-30` — sans la montée de la barre à `z-40`, la page
            // s'assombrirait pendant que l'en-tête resterait allumé. Un voile
            // qui couvre « la page sauf le haut de la page » n'est pas ce que
            // l'ISC demande, et seul ce point-ci le dit.
            entete: [ 4, Math.round(entete.top + entete.height / 2) ],
            // Un point de BARRE : son fond, à droite de la dernière icône.
            barre: [ window.innerWidth - 6, Math.round(barre.top + barre.height / 2) ],
            // Le centre du pad et celui d'une icône de la barre — pour ISC-943.
            pad: [ Math.round(panneau.left + panneau.width / 2), Math.round(panneau.top + panneau.height / 2) ]
          }
        })()
      JS

      # ── ISC-943 : l'empilement se MESURE. ────────────────────────────────────
      dessus_pad = element_au_point(*points["pad"])
      assert_equal "pad", dessus_pad,
        "au centre du pad, le clic doit atteindre le pad — pas le voile (#{largeur} px)"
      dessus_icone = element_au_point_de("[data-testid=tray-toggle-bookmarks]")
      assert_equal "icone", dessus_icone,
        "au centre d'une icône de la My Bar, le clic doit atteindre l'icône — pas le voile (#{largeur} px)"

      ouvert = couleurs_des_points(points.slice("page", "entete", "barre"))
      page.save_screenshot(Rails.root.join("tmp", "1055-apres-#{largeur}.png").to_s)

      js_click "[data-testid=tray-toggle-notes]"
      assert_voile_retire "à la fermeture (#{largeur} px)"

      ferme = couleurs_des_points(points.slice("page", "entete", "barre"))

      puts "MESURE #{largeur} — " + %w[page entete barre].map { |n|
        "#{n} #{ferme[n].inspect}→#{ouvert[n].inspect}"
      }.join(" · ")

      # ── ISC-942, moitié 1 : la page ET l'en-tête s'assombrissent VRAIMENT. ───
      %w[page entete].each do |nom|
        chute = 1.0 - (luminance(ouvert[nom]) / luminance(ferme[nom]))
        assert chute >= CHUTE_MINIMALE,
          "à #{largeur} px, « #{nom} » ne s'assombrit pas : #{ferme[nom].inspect} → #{ouvert[nom].inspect} " \
          "(#{(chute * 100).round(1)} % de luminance perdue, minimum #{(CHUTE_MINIMALE * 100).round} %)"
      end
      ouvert_barre = ouvert["barre"]
      ferme_barre  = ferme["barre"]

      # ── ISC-942, moitié 2 : la My Bar, elle, ne bouge PAS. ───────────────────
      ouvert_barre.each_with_index do |canal, i|
        assert_in_delta ferme_barre[i], canal, TOLERANCE_BARRE,
          "à #{largeur} px, la My Bar change de couleur quand le pad s'ouvre " \
          "(#{ferme_barre.inspect} → #{ouvert_barre.inspect}) — c'est exactement ce que Michael refuse"
      end
    end

    # `elementFromPoint`, rendu en un mot lisible : « pad », « icone », « voile »,
    # ou le testid/la balise de ce qui a répondu. Un diff Minitest sur un mot dit
    # ce qui s'est passé ; un diff sur un nœud DOM ne dit rien.
    def element_au_point(x, y)
      page.evaluate_script(<<~JS, x, y)
        ((x, y) => {
          const el = document.elementFromPoint(x, y)
          if (!el) return "rien"
          if (el.closest("[data-testid=notes-pad]")) return "pad"
          if (el.closest("[data-testid=my-bar-veil]")) return "voile"
          if (el.closest("[data-testid=tray-toggle-bookmarks]")) return "icone"
          return el.dataset.testid || el.tagName.toLowerCase()
        })(arguments[0], arguments[1])
      JS
    end

    def element_au_point_de(selecteur)
      x, y = page.evaluate_script(<<~JS, selecteur)
        ((sel) => {
          const r = document.querySelector(sel).getBoundingClientRect()
          return [ Math.round(r.left + r.width / 2), Math.round(r.top + r.height / 2) ]
        })(arguments[0])
      JS
      element_au_point(x, y)
    end

    def point_de_page_par_defaut
      @point_de_page_par_defaut ||= page.evaluate_script(
        "[ Math.round(window.innerWidth / 2), Math.round(document.querySelector('header').getBoundingClientRect().bottom) + 20 ]"
      )
    end

    # LA COULEUR RENDUE, pas la couleur déclarée. Capture CDP (donc l'image que
    # Chrome compose vraiment), décodée par vips, des pixels lus.
    #
    # UNE SEULE capture par état, plusieurs points lus dedans : deux captures
    # successives d'un même état sont deux instants différents (transition en
    # cours, curseur, animation), et comparer des points prélevés dans des
    # instants différents, c'est comparer autre chose que ce qu'on croit.
    def couleurs_des_points(points)
      image = page.driver.browser.execute_cdp("Page.captureScreenshot", format: "png")
      pixels = Vips::Image.new_from_buffer(Base64.decode64(image["data"]), "")
      echelle = pixels.width.to_f / page.evaluate_script("window.innerWidth")
      points.transform_values do |(x, y)|
        pixels.getpoint((x * echelle).round, (y * echelle).round).first(3).map(&:round)
      end
    end

    def couleur_du_point(x, y)
      couleurs_des_points("p" => [ x, y ]).fetch("p")
    end

    # Rec. 601 — la même pondération que l'œil, pas une moyenne naïve.
    def luminance(rgb)
      0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]
    end
end
