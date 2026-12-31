require "test_helper"

# ISC-902/903 (#1037) — LE COÛT DU BLANC, MESURÉ.
#
# La barre latérale passe de `bg-canvas` à un blanc franc. Le geste est d'une
# ligne ; ce qu'il coûte ne l'est pas : tout ce qui se détachait sur l'ancien
# fond doit encore se détacher sur le nouveau. Une bulle « grise » choisie à
# l'œil sur un fond crème devient invisible sur du blanc — et la personne qui
# s'en aperçoit n'est pas celle qui l'a choisie.
#
# On mesure donc ici, avec la même arithmétique WCAG que le cliquet des teintes
# de fond (#894), les couples que ce changement met en jeu. Les couleurs sont
# LUES dans `application.css` : un token éclairci fait rougir ce banc au lieu de
# laisser une valeur périmée dans un commentaire.
class SidebarSurfacesContrastTest < ActiveSupport::TestCase
  include WcagContrastHelper

  WHITESPACE = "#ffffff".freeze # la surface du panneau depuis ISC-902

  # Le seuil de PERCEPTIBILITÉ d'une surface posée sur une autre, repris tel quel
  # du cliquet des teintes (`BackgroundTintContrastTest::SURFACE_THRESHOLD`) : il n'y
  # a pas deux définitions du « ça se voit » dans la même app.
  SURFACE_THRESHOLD = 1.03
  # AA exige 4,5:1 pour du texte courant. Rien de ce qui vit sur une bulle n'a de
  # raison de descendre sous le seuil AAA de 7:1.
  TEXT_THRESHOLD = 7.0
  # La BULLE se juge plus sévèrement qu'un fond de page. Une teinte de confort
  # peut se contenter d'être devinée ; une bulle de conversation EST la structure
  # du fil — c'est elle qui dit où commence et où finit une prise de parole. On
  # exige donc 1,15:1, au-dessus du seuil de perceptibilité générale : `loam-50`,
  # l'ancien aplat, mesure 1,09:1 sur du blanc et échoue ici exprès.
  BUBBLE_THRESHOLD = 1.15

  # ── #1056 — LE SIGNAL D'APPEL, un troisième registre ──────────────────────
  #
  # #1037 avait déjà séparé deux registres : la teinte de CONFORT, qu'on a le
  # droit de deviner (1,03), et la BULLE, qui est la structure d'un fil et doit
  # se voir (1,15). Le jeton de ping non lu appartient à un troisième, plus
  # exigeant que les deux : c'est ce qu'on doit REPÉRER sans lire, dans une
  # rangée où quatre voisins sont calmes. Il était rendu au plancher de
  # perceptibilité (1,06:1) — Michael a dû SUPPOSER lequel des cinq jetons
  # l'attendait. Chaque partie du marqueur porte donc son seuil, et chacun vient
  # d'une norme ou d'un registre déjà établi ici, pas d'un goût :
  #
  #   • le FOND ≥ le seuil des bulles. Un appel n'est pas moins structurant
  #     qu'une prise de parole ; il n'a aucune raison d'être jugé plus doucement.
  #   • le TRAIT ≥ 3,0 — WCAG 2.1 §1.4.11 « Non-text Contrast », le seuil des
  #     composants d'interface. Une ligne qui marque un état EST un composant.
  #   • le CHIFFRE ≥ 4,5 — WCAG AA texte. Le badge ne fait pas que colorer :
  #     il se lit, et c'est même la seule chose du jeton qui dise COMBIEN.
  CALL_BACKGROUND_THRESHOLD  = BUBBLE_THRESHOLD
  CALL_STROKE_THRESHOLD = 3.0
  CALL_BADGE_THRESHOLD = 4.5

  # ── #1056 — MESURER CE QUI EST PEINT, PAS CE QU'ON A NOTÉ ─────────────────
  #
  # Les couples ci-dessous nommaient leurs tokens en dur (`token("humus-50")`).
  # Un banc écrit ainsi mesure une INTENTION : quelqu'un peut remettre l'ancienne
  # teinte dans la règle CSS sans que rien ne rougisse, puisque le test ne lit
  # pas la règle. Pour le marqueur d'appel, on lit donc la DÉCLARATION —
  # `.tn-ping-circle--unread { background-color: … }` — et on résout son
  # `var(--color-…)`. Effet de bord voulu : une couleur écrite en dur dans cette
  # règle fait rougir le banc au lieu d'y passer inaperçue.
  def declaration_css(selector, property)
    @tokens_css ||= TOKENS_CSS.read
    body = @tokens_css[/^#{Regexp.escape(selector)}\s*\{(.*?)\}/m, 1]
    raise "sélecteur #{selector} introuvable dans #{TOKENS_CSS}" if body.nil?

    value = body[/^\s*#{Regexp.escape(property)}:\s*([^;]+);/, 1]
    raise "#{selector} ne déclare pas #{property}" if value.nil?

    value.strip
  end

  # La couleur d'une déclaration, exigée SOUS FORME DE TOKEN nommé.
  def color_css(selector, property)
    value = declaration_css(selector, property)
    name = value[/var\(--color-([\w-]+)\)/, 1]
    raise "#{selector} { #{property}: #{value} } n'est pas un token nommé" if name.nil?

    token(name)
  end

  # Une teinte posée en TRANSPARENCE (`bg-humus-50/40`) ne vaut pas la teinte :
  # on compose sur le blanc pour mesurer ce que l'œil reçoit vraiment.
  def on_white(hex, alpha)
    channels = rgb(hex).map { |c| ((c * 255 * alpha) + (255 * (1 - alpha))).round }
    format("#%02x%02x%02x", *channels)
  end

  test "chaque surface du panneau blanc reste perceptible" do
    couples = {
      "bulle reçue (loam-100) sur le panneau" => [ token("loam-100"), WHITESPACE ],
      "filet de la bulle envoyée (loam-200) sur le panneau" => [ token("loam-200"), WHITESPACE ],
      "filet gauche du panneau (loam-200) sur le panneau" => [ token("loam-200"), WHITESPACE ],
      "section « Nouveautés » (humus-50) sur le panneau" => [ token("humus-50"), WHITESPACE ],
      "ligne non lue (blanche) sur sa section (humus-50)" => [ WHITESPACE, token("humus-50") ],
      "jeton de ping non lu (règle CSS) sur le panneau" => [ color_css(".tn-ping-circle--unread", "background-color"), WHITESPACE ],
      "panneau blanc sur la page (canvas)" => [ WHITESPACE, token("canvas") ]
    }

    statement = couples.map do |what, (a, b)|
      gap = contraste(a, b)
      [ what, a, b, gap ]
    end

    # Le relevé, IMPRIMÉ : c'est ce qui va dans la PR, et il vient du calcul.
    puts "\n  couple                                                      A         B        écart"
    statement.each { |what, a, b, e| puts format("  %-58s %-9s %-9s %5.2f:1", what, a, b, e) }

    statement.each do |what, _a, _b, gap|
      # Le panneau contre la page est le SEUL couple sous le seuil, et c'est
      # assumé : ce n'est pas sa teinte qui le sépare de la page mais son filet
      # de gauche et son ombre portée. On le mesure quand même — pour que le
      # chiffre soit dit, pas caché.
      next if what.start_with?("panneau blanc sur la page")

      assert_operator gap, :>=, SURFACE_THRESHOLD,
        "#{what} : #{gap}:1 — sous le seuil de perceptibilité #{SURFACE_THRESHOLD}"
    end
  end

  test "le texte des deux camps de bulles reste lisible" do
    current = token("loam-700")
    strong    = token("loam-800")

    couples = {
      "corps sur bulle reçue"  => [ token("loam-100"), strong ],
      "corps sur bulle envoyée" => [ WHITESPACE, strong ],
      "méta sur bulle reçue"   => [ token("loam-100"), current ],
      "méta sur bulle envoyée"  => [ WHITESPACE, current ]
    }

    statement = couples.map { |what, (background, ink)| [ what, background, ink, contraste(background, ink) ] }
    puts "\n  texte                     fond      encre     écart"
    statement.each { |what, f, e, r| puts format("  %-24s %-9s %-9s %6.2f:1", what, f, e, r) }

    statement.each do |what, _f, _e, gap|
      assert_operator gap, :>=, TEXT_THRESHOLD, "#{what} : #{gap}:1, seuil #{TEXT_THRESHOLD}"
    end
  end

  # Le filet contre la dérive. Deux choses qu'on ne veut plus jamais voir sur un
  # panneau blanc, et qui y étaient toutes les deux avant #1037 :
  #   • la bulle reçue rendue en `loam-50`, la teinte EXACTE du canvas ;
  #   • une teinte posée en transparence, qui ne se voit plus une fois composée.
  test "l'ancien aplat de bulle ne passerait plus le seuil des bulles" do
    # Redesign 2026-10-24 : le canvas passe au beige de la charte (#f7f3ea) et
    # n'est plus la valeur EXACTE de loam-50 — mais il en reste indiscernable,
    # et c'est cette ressemblance qui fait le piège.
    assert_operator contraste(token("canvas"), token("loam-50")), :<, 1.03,
      "loam-50 n'est plus la teinte du canvas — le piège que ce banc surveille a changé de forme"

    assert_operator contraste(token("loam-100"), WHITESPACE), :>=, BUBBLE_THRESHOLD,
      "la bulle reçue est retombée sous le seuil des bulles"
    assert_operator contraste(token("loam-50"), WHITESPACE), :<, BUBBLE_THRESHOLD,
      "loam-50 passerait le seuil des bulles : ce banc n'empêche plus la régression qu'il vise"
  end

  # ISC-947 — LE CLIQUET DU MARQUEUR D'APPEL, monté et non contourné.
  #
  # Ce banc gardait le jeton non lu sous `SURFACE_THRESHOLD` (1,03), c'est-à-dire
  # sous la règle des teintes de fond : il mesurait 1,06:1 et passait. Le seuil
  # monte ici à celui de son registre, et le test rougirait si l'on revenait à
  # l'ancienne teinte — c'est l'anti-sonde de la dernière assertion.
  test "le jeton de ping non lu est un signal d'appel, pas une teinte de confort" do
    # Le FOND d'abord, et jugé tout de suite : c'est LUI le défaut de #1056, et
    # une régression doit se lire « 1,06:1, sous le seuil » plutôt que se perdre
    # derrière une déclaration voisine manquante.
    background = color_css(".tn-ping-circle--unread", "background-color")
    background_gap = contraste(background, WHITESPACE)
    assert_operator background_gap, :>=, CALL_BACKGROUND_THRESHOLD,
      "fond du jeton non lu #{background} : #{background_gap}:1 — sous le seuil d'appel #{CALL_BACKGROUND_THRESHOLD}. " \
      "C'est le défaut de #1056 mot pour mot : à 1,06:1 Michael a dû SUPPOSER lequel des cinq jetons l'attendait."

    hover  = color_css(".tn-ping-circle--unread:hover", "background-color")
    line   = declaration_css(".tn-ping-circle--unread", "border-bottom")
    ink   = token(line[/var\(--color-([\w-]+)\)/, 1].to_s)

    # Le trait n'est pas qu'une couleur : un filet d'1 px ne dit pas ce que dit
    # un filet de 3. La largeur est lue et gardée avec le reste.
    assert_operator line[/(\d+)px/, 1].to_i, :>=, 3,
      "le trait du marqueur d'appel est retombé sous 3 px : #{line}"

    statement = [
      [ "fond du jeton non lu (règle CSS) sur le panneau",  background,   WHITESPACE,             CALL_BACKGROUND_THRESHOLD ],
      [ "fond au SURVOL (règle CSS) sur le panneau",        hover, WHITESPACE,             CALL_BACKGROUND_THRESHOLD ],
      [ "trait bas du jeton (règle CSS) sur le panneau",    ink,  WHITESPACE,             CALL_STROKE_THRESHOLD ],
      [ "badge du compte (brand-600) sur le panneau",       token("brand-600"), WHITESPACE, CALL_BADGE_THRESHOLD ],
      [ "chiffre du badge (blanc) sur le badge",            WHITESPACE, token("brand-600"), CALL_BADGE_THRESHOLD ]
    ].map { |what, a, b, threshold| [ what, a, b, contraste(a, b), threshold ] }

    puts "\n  marqueur du ping non lu                              A         B        écart   seuil"
    statement.each { |what, a, b, e, s| puts format("  %-51s %-9s %-9s %5.2f:1  %5.2f", what, a, b, e, s) }

    statement.each do |what, _a, _b, gap, threshold|
      assert_operator gap, :>=, threshold, "#{what} : #{gap}:1 — sous le seuil #{threshold} de son registre"
    end

    # L'ANTI-SONDE. Le fond d'avant (#1037) était `humus-50`, et comme la règle
    # est LUE, y revenir fait rougir la ligne « fond du jeton non lu » ci-dessus.
    # On garde quand même la mesure nue : elle dit POURQUOI 1,06:1 ne suffit pas.
    before = contraste(token("humus-50"), WHITESPACE)
    puts format("  %-51s %-9s %-9s %5.2f:1  %5.2f  (refusé)", "AVANT #1056 — fond humus-50 sur le panneau",
                token("humus-50"), WHITESPACE, before, CALL_BACKGROUND_THRESHOLD)
    assert_operator before, :<, CALL_BACKGROUND_THRESHOLD,
      "humus-50 repasserait le seuil d'appel : le cliquet ne garde plus rien"

    # Et le trait d'avant, le jaune pâle littéral qui n'était même pas un token.
    assert_operator contraste("#ffe88b", WHITESPACE), :<, CALL_STROKE_THRESHOLD,
      "l'ancien trait jaune passerait le seuil des composants : mesure à revoir"
  end

  test "les teintes du panneau ne sont plus posées en transparence" do
    statement = [
      [ "section « Nouveautés », avant (humus-50 à 40 %)", on_white(token("humus-50"), 0.40) ],
      [ "bulle d'explication, avant (humus-50 à 60 %)",    on_white(token("humus-50"), 0.60) ],
      [ "les deux, après (humus-50 plein)",                token("humus-50") ]
    ].map { |what, hex| [ what, hex, contraste(hex, WHITESPACE) ] }

    puts "\n  teinte du panneau sur blanc                        composée   écart"
    statement.each { |what, hex, e| puts format("  %-49s %-10s %5.2f:1", what, hex, e) }

    before40, before60, after = statement.map(&:last)
    assert_operator after, :>=, SURFACE_THRESHOLD, "la teinte pleine ne se voit pas non plus"
    assert_operator before40, :<, SURFACE_THRESHOLD, "la version à 40 % se voyait : rien à corriger ?"
    assert_operator before60, :<, after, "la version à 60 % ne gagne rien à passer au plein"
  end
end
