require "application_system_test_case"

# ── #1344 — LE NŒUD CAPTURÉ MEURT ENTRE LA CAPTURE ET LE GESTE ───────────────
#
# `js_fill`, `js_submit` et `js_click` ont tous la même forme : un `find` qui
# CAPTURE un nœud, puis un ou plusieurs `execute_script` qui s'en servent. Entre
# les deux, chaque instruction est un aller-retour WebDriver, et un rendu Turbo
# qui remplace le nœud suffit à le périmer.
#
# CE BANC POSE LA MORT DU NŒUD À L'INSTANT EXACT DU DÉFAUT, et c'est ce qui le
# distingue d'un banc qui espérerait retomber sur la course. Un vrai rendu Turbo
# serait la cause NATURELLE, mais pas une cause DATÉE : on relancerait le tirage
# au sort qu'on est justement en train de supprimer, et un banc qui n'est rouge
# qu'une fois sur trois ne prouve rien. On enveloppe donc `find`/`find_field`
# pour remplacer le nœud JUSTE APRÈS l'avoir rendu — le défaut, à la
# milliseconde, à tous les coups. Ce que le helper doit encaisser est le même
# fait dans les deux cas : la référence qu'il tient ne désigne plus rien.
#
# LA POISON EST À UN COUP. La reprise refait le `find`, et la deuxième capture
# est saine : c'est très exactement ce qu'un rendu Turbo laisse derrière lui.
class JsHelpersNoeudPerimeTest < ApplicationSystemTestCase
  # Le banc est posé DANS la page, pas dans l'application : ce qui est éprouvé
  # ici est l'outillage de test, et il doit l'être sans qu'un écran métier
  # puisse changer le verdict en changeant de forme. Les compteurs vivent sur
  # des attributs `onclick`/`onsubmit` — les écouteurs posés par `addEventListener`
  # ne survivraient pas au `cloneNode`, les attributs si, et c'est eux qui font
  # de l'unicité (ISC-1415) une mesure et non une espérance.
  BANC = <<~JS.freeze
    (() => {
      window.__tnClics = 0
      window.__tnSubmits = 0
      window.__tnEnfoncements = 0
      document.querySelectorAll('[data-banc]').forEach((n) => n.remove())
      const hote = document.createElement('div')
      hote.dataset.banc = 'hote'
      hote.style.cssText = 'position:relative;z-index:99999;padding:24px;background:#fff'
      hote.innerHTML = `
        <form data-banc="form" onsubmit="window.__tnSubmits++; return false">
          <input data-banc="champ" id="banc-champ" name="banc_champ" type="text">
          <button data-banc="bouton" data-testid="banc-bouton" type="button"
                  onclick="window.__tnClics++">Cliquer</button>
          <button data-banc="envoyer" data-testid="banc-envoyer" type="submit">Envoyer</button>
          <button data-banc="enfoncer" data-testid="banc-enfoncer" type="button"
                  onmousedown="window.__tnEnfoncements++" onclick="window.__tnClics++">Enfoncer</button>
        </form>
        <div style="position:relative">
          <button data-banc="dessous" data-testid="banc-dessous" type="button"
                  onclick="window.__tnClics++">Dessous</button>
          <div data-banc="calque" data-testid="banc-calque"
               style="position:absolute;inset:0;z-index:5;background:rgba(0,0,0,.2)"></div>
        </div>
        <button data-banc="loin" data-testid="banc-loin" type="button"
                style="position:fixed;top:-500px;left:20px" onclick="window.__tnClics++">Loin</button>`
      document.body.prepend(hote)
    })()
  JS

  setup do
    @user = users(:one)
    sign_in_as @user
    visit root_path(ancienne: 1)
    # Le banc n'est posé qu'APRÈS la connexion : `sign_in_as` passe lui-même par
    # `js_fill`/`js_submit`, et une capture empoisonnée là n'éprouverait rien.
    page.execute_script(BANC)
    assert_selector "[data-testid=banc-bouton]"
    # Le compteur repart à zéro : `sign_in_as` a lui-même capturé trois nœuds,
    # et ce sont les captures DU GESTE ÉPROUVÉ qui font l'oracle.
    @captures = 0
  end

  # ── L'INSTRUMENT ────────────────────────────────────────────────────────────
  #
  # `perimer_les_prochaines_captures!(n)` arme le poison pour les n prochaines
  # captures. `captures` compte combien de fois le helper a demandé un nœud —
  # c'est l'oracle de « la reprise n'a pas été consommée » (ISC-1416).

  def find(*args, **options)
    noeud = super
    perimer!(noeud)
    noeud
  end

  def find_field(*args, **options)
    noeud = super
    perimer!(noeud)
    noeud
  end

  def perimer_les_prochaines_captures!(nombre)
    @a_perimer = nombre
    @captures = 0
  end

  attr_reader :captures

  def perimer!(noeud)
    @captures = @captures.to_i + 1
    return if @a_perimer.to_i.zero?

    @a_perimer -= 1
    # Le nœud est REMPLACÉ, pas seulement retiré : la reprise doit retrouver un
    # élément qui répond au même sélecteur, comme après un rendu Turbo.
    page.execute_script("arguments[0].replaceWith(arguments[0].cloneNode(true))", noeud)
  end

  # ── ISC-1413 · ISC-1415 ─────────────────────────────────────────────────────

  test "js_click rejoue le geste entier quand le nœud meurt après la capture" do
    perimer_les_prochaines_captures!(1)
    js_click "[data-testid=banc-bouton]"

    assert_equal 2, captures, "la reprise doit REFAIRE le find, pas rejouer le script sur le nœud mort"
    assert_equal 1, page.evaluate_script("window.__tnClics"),
                 "le clic est parti exactement une fois : Selenium résout la référence AVANT d'exécuter, " \
                 "donc le geste périmé n'a pas eu lieu et le rejeu ne peut pas doubler"
  end

  test "js_click encaisse plusieurs péremptions d'affilée" do
    perimer_les_prochaines_captures!(3)
    js_click "[data-testid=banc-bouton]"

    assert_equal 4, captures
    assert_equal 1, page.evaluate_script("window.__tnClics")
  end

  # ── ISC-1414 ────────────────────────────────────────────────────────────────

  test "js_fill rejoue le geste entier quand le champ meurt après la capture" do
    perimer_les_prochaines_captures!(1)
    js_fill "banc_champ", "Ambroise"

    assert_equal 2, captures
    assert_equal "Ambroise", page.evaluate_script("document.querySelector('[data-banc=champ]').value")
  end

  test "js_submit rejoue le geste entier sans doubler la soumission" do
    perimer_les_prochaines_captures!(1)
    js_submit "[data-testid=banc-envoyer]"

    assert_equal 2, captures
    assert_equal 1, page.evaluate_script("window.__tnSubmits"),
                 "un requestSubmit ne part jamais deux fois"
  end

  # `evenement:` — ce qui se choisit à l'ENFONCEMENT (`people-picker`) et que
  # `el.click()` ne toucherait jamais. Le compteur vit sur un attribut
  # `onmousedown`, qui survit au `cloneNode` : la reprise est mesurée ici aussi.
  test "js_click dispatche un mousedown quand on le lui demande, reprise comprise" do
    perimer_les_prochaines_captures!(1)
    js_click "[data-testid=banc-enfoncer]", evenement: "mousedown"

    assert_equal 2, captures
    assert_equal 1, page.evaluate_script("window.__tnEnfoncements")
    assert_equal 0, page.evaluate_script("window.__tnClics"), "un mousedown n'est pas un clic"
  end

  # ── ISC-1416 — LE GARDE N'EST PAS AVALÉ, ET IL NE COÛTE PAS UNE REPRISE ─────

  test "un élément recouvert échoue toujours, sans consommer de reprise" do
    erreur = assert_raises(Minitest::Assertion) { js_click "[data-testid=banc-dessous]" }

    assert_match(/recouvert par <div>/, erreur.message)
    assert_equal 1, captures, "un recouvrement durable ne doit pas déclencher de reprise"
    assert_equal 0, page.evaluate_script("window.__tnClics")
  end

  test "un élément hors de l'écran échoue toujours, sans consommer de reprise" do
    # `visible: :all` parce que chromedriver refuse déjà un nœud hors du
    # viewport : sans ça, `find` échoue AVANT le garde et on n'éprouverait
    # rien. Les options passent à `find` telles quelles (#1094).
    erreur = assert_raises(Minitest::Assertion) { js_click "[data-testid=banc-loin]", visible: :all }

    assert_match(/hors de l'écran/, erreur.message)
    assert_equal 1, captures
    assert_equal 0, page.evaluate_script("window.__tnClics")
  end

  # ── ISC-1418 — LE MESSAGE D'ÉPUISEMENT DIT CE QUI S'EST PASSÉ ───────────────
  #
  # Le seuil est passé court ICI, et seulement ici : ce banc éprouve le helper
  # lui-même, et attendre le seuil partagé lui coûterait 20 s pour mesurer un
  # message. Aucun test métier ne fixe de seuil — c'est ce que l'ISC interdit.
  test "quand la reprise s'épuise, le message nomme le sélecteur, les reprises et le seuil" do
    perimer_les_prochaines_captures!(10_000)
    erreur = assert_raises(Minitest::Assertion) do
      sur_le_noeud_vivant!("js_click [data-testid=banc-bouton]", timeout: 0.5) do
        page.execute_script("arguments[0].click()", find("[data-testid=banc-bouton]"))
      end
    end

    assert_match(/\[data-testid=banc-bouton\]/, erreur.message)
    assert_match(/reprise/i, erreur.message)
    assert_match(/0\.5/, erreur.message)
    assert_equal 0, page.evaluate_script("window.__tnClics")
  end
end
