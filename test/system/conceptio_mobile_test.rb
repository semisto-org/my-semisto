require "application_system_test_case"

# 7b.4-V1 T9 (ISC-511) — les parcours clés de l'éditeur en VIEWPORT MOBILE
# (390 × 844) : tracer (chaîne outil→patch→panneau), composer (steppers),
# commenter (fil ancré + résolution). Même doctrine que le banc desktop : les
# clics SVG synthétiques ne sont pas pilotés (motif de perte Selenium documenté)
# — le tracé au doigt est prouvé par l'intégration + la passe navigateur ; ici
# on prouve que TOUTE la chaîne UI tient et s'opère à 390 px, sans hover requis,
# avec des cibles tactiles ≥ 44 px et zéro débordement horizontal.
class ConceptioMobileTest < ApplicationSystemTestCase
  MOBILE_VIEWPORT = [ 390, 844 ].freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt mobile", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                recordable: Patch.new(name: "Verger nourricier",
                                                      vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ]),
                                title: "Verger nourricier")
    page.driver.browser.manage.window.resize_to(*MOBILE_VIEWPORT)
  end

  teardown do
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  # L'oracle de débordement du banc visuel (T8b) : le document ne déborde pas
  # de son viewport — un layout qui force le scroll horizontal est un échec.
  def assert_no_horizontal_overflow(context)
    overflow = page.evaluate_script(
      "document.documentElement.scrollWidth - document.documentElement.clientWidth"
    ).to_i
    assert overflow <= 0, "#{context} : débordement horizontal de #{overflow}px à 390px"
  end

  test "tracer : l'éditeur mobile monte, l'outil patch est tactile, la sélection charge le panneau" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    assert_selector "[data-testid=canvas-tools]"
    assert_selector "[data-patch-id='#{@patch.id}']"
    assert_no_horizontal_overflow "éditeur"

    # Cibles tactiles (ISC-511) : chaque outil du rail fait ≥ 44 px de haut ET
    # de large — mesuré, pas supposé.
    %w[tool-patch tool-comment].each do |tool|
      rect = page.evaluate_script("document.querySelector('[data-testid=#{tool}]').getBoundingClientRect()")
      assert rect["width"] >= 44, "#{tool} : cible #{rect['width']}px de large (< 44)"
      assert rect["height"] >= 44, "#{tool} : cible #{rect['height']}px de haut (< 44)"
    end

    # La chaîne sélection→panneau (fin du geste de tracé) à 390 px.
    visit project_conception_editor_path(@design, selected: @patch.id)
    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=patch-panel]"
    end
    assert_selector "[data-vertex-index]", count: 4
    assert_no_horizontal_overflow "panneau patch"
  end

  test "composer : les steppers pilotent la quantité maître au doigt" do
    item = Recording.compose!(bucket: @design, creator: @user,
                              recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier",
                                                          strata: "shrub", status: "validated"),
                              title: "Cassissier")
    line = Recording.compose!(bucket: @design, creator: @user, parent: @patch,
                              recordable: PatchItem.new(palette_item: item.recordable, quantity: 12), title: nil)
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=quantity-plus-#{line.id}]" # attend le frame
      rect = page.evaluate_script("document.querySelector('[data-testid=quantity-plus-#{line.id}]').getBoundingClientRect()")
      assert rect["height"] >= 24, "stepper illisible au doigt (#{rect['height']}px)"
      find("[data-testid=quantity-plus-#{line.id}]").click
      assert_selector "[data-testid=patch-quantity]", text: "13 plants"
    end
    assert_equal 13, line.recordable.reload.quantity
    assert_no_horizontal_overflow "composition"
  end

  test "commenter : le fil ancré s'ouvre, prend une réponse et se résout à 390px" do
    annotation = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                    recordable: Annotation.new(body: "Le sol est acide ici ?", x: 0.35, y: 0.4), title: nil)
    sign_in_as @user
    visit project_conception_editor_path(@design, annotation: annotation.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=annotation-body]", text: "Le sol est acide ici ?"
      assert_selector "[data-testid=comment-form]"
    end
    assert_no_horizontal_overflow "fil d'annotation"

    # L'éditeur partagé (Lexxy, ISC-600) : promotion d'abord, la valeur ensuite.
    assert_selector "#cn-selection lexxy-editor .lexxy-editor__content", wait: 10
    page.execute_script('document.querySelector("#cn-selection lexxy-editor").value = "<div>Oui — châtaignier possible.</div>"')
    page.execute_script('document.querySelector("#cn-selection [data-testid=comment-form]").requestSubmit()')
    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=comment]", text: "Oui — châtaignier possible."
      find("[data-testid=annotation-resolve-toggle]").click
    end
    assert_no_selector "[data-annotation-id='#{annotation.id}']"
    assert annotation.recordable.reload.resolved?
  end
end
