require "application_system_test_case"

# #885 — « quand je passe sur un lien, je veux qu'il soit bleu et souligné »
# (Michael, 2026-08-24). Une règle d'interface GLOBALE, pas une retouche d'écran.
#
# Ce test ne regarde pas, il MESURE : `getComputedStyle` sur le lien à l'état
# survolé, sur plusieurs écrans. C'est la méthode du registre de parité visuelle
# du projet — un œil ne distingue pas #2377d2 de #2b6cb0, un relevé si.
#
# Le test qui MORD est celui posé sur un lien PORTANT UN UTILITAIRE DE COULEUR :
# en Tailwind v4, une règle écrite dans `@layer components` est écrasée par les
# utilitaires. Une règle mal placée passerait donc sur un lien nu et échouerait
# silencieusement sur la moitié de l'app. C'est le piège que ce fichier garde.
class LinkAffordanceTest < ApplicationSystemTestCase
  LINK = "rgb(91, 87, 129)".freeze   # --color-link: prune #5b5781 (redesign 2026-10-24, était #2377d2)

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    sign_in_as @user
  end

  # `a { transition: color 0.15s ease }` : un relevé pris trop tôt lit une teinte
  # INTERMÉDIAIRE (mesuré : rgb(43,112,186) au lieu de rgb(35,119,210)). On ne
  # dort pas — on relit jusqu'à ce que deux lectures consécutives s'accordent.
  def style_stabilise(el)
    previous = nil
    12.times do
      current = page.evaluate_script(<<~JS, el)
        (() => {
          const s = getComputedStyle(arguments[0])
          return { color: s.color, decoration: s.textDecorationLine, outline: s.outlineWidth }
        })()
      JS
      return current if current == previous
      previous = current
      sleep 0.05
    end
    previous
  end

  # Le survol réel : `hover` CSS ne se simule pas en posant une classe. On amène
  # le pointeur sur l'élément et on relève ce que le navigateur applique.
  def releve_au_survol(selector)
    el = find(selector, match: :first)
    scroll_to el, align: :center
    el.hover
    style_stabilise(el)
  end

  def assert_affordance(statement, either)
    assert_equal LINK, statement["color"], "#{either} : le lien doit devenir bleu au survol"
    assert_includes statement["decoration"].to_s, "underline", "#{either} : le lien doit se souligner au survol"
  end

  test "un lien PORTANT un utilitaire de couleur reçoit quand même l'affordance" do
    # C'est LE cas qui échoue quand la règle est écrite dans une couche.
    visit root_path(ancienne: 1)
    link = "a[class*='text-loam-'], a[class*='text-brand-']"
    assert_selector link, match: :first
    assert_affordance releve_au_survol(link), "lien à utilitaire de couleur (accueil)"
  end

  test "l'affordance vaut sur plusieurs écrans" do
    [ [ root_path(ancienne: 1), "accueil" ],
      [ project_path(@project), "projet" ],
      [ my_tasks_path(ancienne: 1), "mes tâches" ],
      [ my_activity_path(ancienne: 1), "mon activité" ],
      [ my_bookmarks_path(ancienne: 1), "mes bookmarks" ] ].each do |path, name|
      visit path
      target = "main a:not([role]):not(.btn)"
      next unless has_selector?(target, match: :first, wait: ATTENTE_SERVEUR)
      assert_affordance releve_au_survol(target), name
    end
  end

  test "le focus clavier reçoit le MÊME signalement que la souris" do
    visit root_path(ancienne: 1)
    # `:focus-visible` ne s'accorde qu'à un focus dont Chrome juge la MODALITÉ
    # clavier. Un `element.focus()` scripté ne suffit pas — on pose donc le focus
    # sur l'élément, puis on en SORT et on y REVIENT par de vraies frappes Tab :
    # la dernière est un événement clavier authentique, et c'est lui qui décide.
    #
    # #1350 — TOUT LE GESTE TIENT DANS UNE SEULE REPRISE, capture comprise : la
    # mesure porte sur UN nœud précis, et `document.activeElement === arguments[0]`
    # n'aurait plus de sens si le `find` se refaisait entre le focus et la lecture.
    # Le geste rejoué ne pose qu'un focus et deux Tab — rien qui parte deux fois.
    statement = sur_le_noeud_vivant!("premier lien de contenu, au focus clavier") do
      el = find("main a:not([role]):not(.btn)", match: :first)
      scroll_to el, align: :center
      page.execute_script("arguments[0].focus()", el)
      page.driver.browser.action.key_down(:shift).send_keys(:tab).key_up(:shift).perform
      page.driver.browser.action.send_keys(:tab).perform

      assert page.evaluate_script("document.activeElement === arguments[0]", el),
             "le Tab n'est pas revenu sur le lien — la mesure ne dirait rien"
      style_stabilise(el)
    end
    assert_equal LINK, statement["color"], "informer la souris et oublier le clavier ne fait que la moitié du travail"
    assert_includes statement["decoration"].to_s, "underline"
    refute_equal "0px", statement["outline"], "l'anneau de focus existant ne doit pas être dégradé"
  end

  test "les entrées de menu et les onglets gardent leur traitement propre" do
    # Exceptions ASSUMÉES : bleuir un menu ··· en ferait un champ de mines.
    visit root_path(ancienne: 1)
    %w[menuitem tab button].each do |role|
      next unless has_selector?("a[role=#{role}]", match: :first, wait: 1)
      statement = releve_au_survol("a[role=#{role}]")
      refute_equal LINK, statement["color"], "a[role=#{role}] n'est pas un lien de contenu"
    end
  end
end
