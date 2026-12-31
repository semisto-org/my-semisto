require "application_system_test_case"

# ISC-956/957 (#1061) — CE QUE SEUL UN NAVIGATEUR PEUT TRANCHER.
#
#   1. Le rail passe de six à SEPT segments. Un segment de plus dans une colonne
#      de tableau, c'est une largeur qui peut ne plus tenir : on mesure le rail
#      et le document, on ne les regarde pas.
#   2. La mise en veille se pose DEPUIS LA LISTE — « c'est un geste de réunion ».
#      Le bouton vit dans un conteneur `overflow-x-auto` (#1053), qui rogne aussi
#      en vertical : on vérifie donc qu'une personne peut réellement l'atteindre
#      (`elementFromPoint`), pas seulement qu'il existe dans le DOM.
class ConceptioDesignLifecycleSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)
    @chantier = Project.create!(hub: @hub, name: "Beauvechain", kind: "design", creator: @user,
                                access: "all_access", design_phase: "co_management")
    @chantier.project_memberships.create!(user: @user)
    @autre = Project.create!(hub: @hub, name: "Chiny", kind: "design", creator: @user,
                             access: "all_access", design_phase: "detailed_design")
  end

  test "ISC-956 : le rail à sept segments tient dans sa colonne, sans pousser le document" do
    sign_in_as @user
    visit conceptio_designs_path
    assert_selector "[data-testid=row-phase]", text: "Co-gestion"

    statement = page.evaluate_script(<<~JS)
      (() => {
        const rail = document.querySelector('[data-testid=phase-rail]')
        const r = rail.getBoundingClientRect()
        const cell = rail.closest('td').getBoundingClientRect()
        return {
          segments: rail.children.length,
          allumes: [...rail.children].filter(s => s.className.includes('bg-brand-500')).length,
          largeur: Math.round(r.width),
          deborde: r.right > cell.right + 1,
          documentLargeur: Math.round(document.documentElement.scrollWidth),
          viewport: Math.round(document.documentElement.clientWidth)
        }
      })()
    JS

    assert_equal 7, statement["segments"], "le rail se dérive de DESIGN_PHASES : sept phases, sept segments"
    assert_equal 6, statement["allumes"], "Co-gestion est la sixième phase : six segments allumés sur sept"
    assert_operator statement["largeur"], :>, 0
    assert_not statement["deborde"], "le rail déborde de sa cellule"
    assert_operator statement["documentLargeur"], :<=, statement["viewport"] + 1,
      "le septième segment ne doit pas pousser la page"
  end

  test "ISC-957 : la veille se pose depuis la liste, et le chantier garde sa phase" do
    sign_in_as @user
    visit conceptio_designs_path

    # Le bouton n'est révélé qu'au SURVOL de la ligne (motif du dépôt pour les
    # actions secondaires d'un tableau, `administratio/members`). Selenium ne
    # survole pas de façon fiable : on lève l'opacité comme le ferait la souris,
    # puis on demande à la page qui reçoit le clic — c'est le ROGNAGE qu'on
    # cherche (#1053), pas une opacité qu'on vient de poser soi-même.
    #
    # #1350 — LA LIGNE SE DÉSIGNE PAR SON NOM, plus par un nœud gardé en
    # variable : les trois gestes qui suivent refont chacun leur `find`, sous la
    # reprise partagée.
    reveler_les_actions!("Beauvechain")
    assert_selector "[data-testid=put-on-hold]"
    assert_atteignable!("Beauvechain", "[data-testid=put-on-hold]",
                        "le bouton de mise en veille est rogné par le conteneur à défilement (#1053)")

    accept_confirm { js_click_dans("Beauvechain", "[data-testid=put-on-hold]") }

    attendre_en_base!("la mise en veille n'a pas atterri") { @chantier.reload.design_on_hold? }
    assert_equal "co_management", @chantier.design_phase, "la veille n'efface pas l'étape"

    assert_selector "[data-testid=row-hold]", text: "En veille"
    assert_selector "[data-testid=row-phase]", text: "Co-gestion"
    assert_selector "[data-testid=hold-chip]", text: /En veille 1/

    # …et le chip transversal ne montre QUE celui qui dort.
    find("[data-testid=hold-chip]").click
    assert_selector "[data-testid=design-row]", count: 1
    assert_selector "[data-testid=design-row-link]", text: "Beauvechain"
  end

  test "captures du cycle de vie, 1440" do
    @autre.put_design_on_hold!(reason: "Permis bloqué à l'urbanisme", since: Date.new(2026, 7, 3))
    sign_in_as @user
    page.driver.browser.manage.window.resize_to(1440, 1100)
    visit conceptio_designs_path
    assert_selector "[data-testid=row-hold]"

    folder = Rails.root.join("tmp/screenshots")
    FileUtils.mkdir_p(folder)
    puts "SHOT liste: #{page.save_screenshot(folder.join('1061-projets-veille-1440.png').to_s)}"

    # La demande classée sans suite, et l'endroit où on la retrouve.
    request = Project.create!(hub: @hub, name: "Genappe", kind: "design", creator: @user,
                              access: "all_access", design_phase: "offer")
    request.drop_design!(outcome: "declined", note: "Budget trop serré", on: Date.new(2026, 8, 12))
    visit conceptio_requests_path
    find("[data-testid=dropped-section] summary").click
    assert_selector "[data-testid=dropped-row]"
    puts "SHOT classées: #{page.save_screenshot(folder.join('1061-classees-sans-suite-1440.png').to_s)}"
  end

  private

  # #1350 — la ligne se retrouve À CHAQUE FOIS par son nom. Elle était cherchée
  # une fois, indexée dans un Hash, puis gardée en variable pendant trois gestes :
  # un re-rendu du tableau entre deux la périmait, et l'échec accusait le nœud
  # mort plutôt que le code fautif.
  def ligne_de(name) = find("[data-testid=design-row]", text: name)

  # Lève l'opacité du groupe d'actions, comme le ferait le survol.
  def reveler_les_actions!(name)
    sur_le_noeud_vivant!("actions de la ligne #{name}") do
      page.execute_script("arguments[0].closest('form').style.opacity = 1",
                          ligne_de(name).find("[data-testid=put-on-hold]", visible: :all).native)
    end
  end

  # `js_click` du socle cherche dans la PAGE ; ici il faut le bouton de CETTE
  # ligne — plusieurs lignes portent le même testid. Le geste reste écrit ici,
  # mais c'est la reprise PARTAGÉE qui le tient, pas une boucle locale, et le
  # `find` est DANS le bloc — un seul geste à effet par enveloppe (ISC-1433).
  def js_click_dans(name, selector)
    sur_le_noeud_vivant!("clic sur #{selector} dans la ligne #{name}") do
      el = ligne_de(name).find(selector, visible: :all)
      page.execute_script("arguments[0].scrollIntoView({ block: 'center' }); arguments[0].click()", el.native)
    end
  end

  # Présence ≠ cliquabilité — la leçon d'#1053. On demande à la page QUI reçoit
  # le clic à l'aplomb du bouton ; un nœud rogné rend le contenu derrière lui.
  # Les deux instructions sont sans EFFET (un défilement et une lecture) : les
  # rejouer ensemble ne peut rien envoyer deux fois.
  def assert_atteignable!(name, selector, message)
    received = sur_le_noeud_vivant!("atteignabilité de #{selector} dans la ligne #{name}") do
      el = ligne_de(name).find(selector, visible: :all)
      page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", el.native)
      page.evaluate_script(<<~JS, el.native)
        ((node) => {
          const r = node.getBoundingClientRect()
          const top = document.elementFromPoint(Math.round(r.left + r.width / 2), Math.round(r.top + r.height / 2))
          return top === node || node.contains(top) || (top && top.contains(node)) ? "ok" : "rogne"
        })(arguments[0])
      JS
    end
    assert_equal "ok", received, message
  end
end
