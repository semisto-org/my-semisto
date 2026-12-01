require "application_system_test_case"

# ISC-603→607 — les croquis dans un vrai navigateur : le rendu CLIENT des
# traits servis par le serveur (la chaîne donnée → perfect-freehand → path),
# l'empilement au-dessus du plan qui reste cliquable à travers (ISC-604),
# l'œil personnel qui survit au rechargement (ISC-605, patron ISC-554) et le
# plein écran qui masque puis rend le chrome (ISC-607).
#
# Le GESTE de dessin (pointerdown → trait) n'est PAS piloté ici — les
# événements pointeur synthétiques sur SVG sont le motif de perte documenté du
# banc ; il est prouvé par l'intégration (persistance) + la passe navigateur
# réelle (ISC-603).
class ConceptioSketchTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, hub: @hub, interface: "conceptio")

    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                recordable: Patch.new(name: "Verger",
                                                      vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ]),
                                title: "Verger")
    @layer = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                recordable: SketchLayer.new(name: "Relevé du 18 août", strokes: [
                                  { "tool" => "pen", "color" => "#d64545", "size" => 5,
                                    "points" => [ [ 0.3, 0.3, 0.5 ], [ 0.5, 0.35, 0.5 ], [ 0.7, 0.5, 0.5 ] ] }
                                ]),
                                title: "Relevé du 18 août")
  end

  test "server-fed strokes render client-side, above a plan that stays clickable through them" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    assert_selector "[data-testid=tool-draw]"
    assert_selector "[data-testid=sketch-panel]"
    # Le rendu client a peint le trait servi par le serveur.
    assert_selector "[data-sketch-layer='#{@layer.id}'] path"

    # ISC-604 — cliquable À TRAVERS : le trait rouge passe sur le patch, et le
    # hit-testing réel (elementFromPoint — ce que fait un clic) atteint le
    # patch, pas le croquis.
    hit = page.evaluate_script(<<~JS)
      (() => { const p = document.querySelector("[data-patch-id='#{@patch.id}'] polygon");
        const r = p.getBoundingClientRect();
        const el = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2);
        return el?.closest("[data-patch-id]")?.dataset?.patchId ?? null })()
    JS
    assert_equal @patch.id.to_s, hit, "un croquis affiché ne vole jamais un clic au plan"
  end

  test "the per-layer eye is personal display state and survives a reload (ISC-605)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    assert_selector "[data-sketch-layer='#{@layer.id}'] path"

    find("[data-testid=sketch-panel] summary").click
    find("[data-testid=sketch-eye-#{@layer.id}]").click
    layer_hidden = "document.querySelector(\"[data-sketch-layer='#{@layer.id}']\").style.display === 'none'"
    assert page.evaluate_script(layer_hidden), "l'œil éteint masque le calque"

    # #1224 — même raison qu'au banc de l'éditeur : la préférence part groupée,
    # et on ne recharge qu'une fois le serveur l'ayant acquittée. Ce n'est pas un
    # délai, c'est une condition — la page publie son état de rangement.
    attendre_les_prefs_rangees!

    visit project_conception_editor_path(@design)
    assert_selector "[data-testid=sketch-panel]"
    assert page.evaluate_script(layer_hidden), "le réglage personnel survit au rechargement"

    find("[data-testid=sketch-panel] summary").click
    find("[data-testid=sketch-eye-#{@layer.id}]").click
    assert_not page.evaluate_script(layer_hidden), "l'œil rallume le calque"
  end

  test "immersive mode hides the chrome and the rail, then gives everything back (ISC-607)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    assert_selector "[data-testid=editor-project]", text: "Les Griants"
    assert_selector "[data-testid=waspa-layers]"

    find("[data-testid=immersive-toggle]").click
    assert_no_selector "[data-testid=editor-project]"
    assert_no_selector "[data-testid=waspa-layers]", visible: true
    # La bande basse — les calques WalOnMap du mode notes — reste là.
    assert_selector "[data-testid=data-layers-panel]"
    assert_selector "[data-testid=canvas-tools]"

    find("[data-testid=immersive-toggle]").click
    assert_selector "[data-testid=editor-project]", text: "Les Griants"
    assert_selector "[data-testid=waspa-layers]"
  end
end
