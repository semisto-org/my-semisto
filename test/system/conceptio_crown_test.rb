require "application_system_test_case"

# ISC-1379/1380 (#1324) — LE HOUPPIER DANS UN VRAI NAVIGATEUR. L'intégration
# prouve que le serveur rend le bon rayon ; ce qui se prouve ICI est l'autre
# moitié — que la saisie du panneau ressort en cercle sur le plan, et que le
# cercle vit dans le même groupe que le plant (donc qu'il suit la caméra et le
# drag sans une ligne de JS de plus).
class ConceptioCrownTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Les houppiers", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    # Scène calée à 20 px/m : un houppier de 8 m y fait 80 px monde de rayon.
    @concept.recordable.update!(width_m: 80, height_m: 45, calibration: { "px_per_m" => 20 })

    @noyer = palette("Juglans regia", "Noyer", "canopy")
    @noisetier = palette("Corylus avellana", "Noisetier", "shrub")
    @ciboulette = palette("Allium schoenoprasum", "Ciboulette", "herbaceous")
    # Une parcelle tracée : elle donne au plan son décor, et elle écarte l'invite
    # « Pas encore de fond de plan » qui recouvre le centre d'une scène vierge.
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @concept, title: "Verger nourricier",
                                recordable: Patch.new(name: "Verger nourricier", state: "validated",
                                                      vertices: [ [ 0.18, 0.2 ], [ 0.78, 0.2 ], [ 0.78, 0.72 ], [ 0.18, 0.72 ] ]))
  end

  def palette(latin, commun, strata)
    Recording.compose!(bucket: @design, creator: @user, title: commun,
                       recordable: PaletteItem.new(name: latin, common_name: commun, strata: strata)).recordable
  end

  def plant(item, x:, y:, number:, diameter_cm: nil, parent: nil)
    Recording.compose!(bucket: @design, creator: @user, parent: parent || @concept, title: nil,
                       recordable: PlantMarker.new(x: x, y: y, number: number, palette_item: item,
                                                   species_name: item.name, diameter_cm: diameter_cm))
  end

  test "trois houppiers de strates différentes se dessinent à leur vraie taille" do
    grand = plant(@noyer, x: 0.32, y: 0.45, number: 1, diameter_cm: 800)
    moyen = plant(@noisetier, x: 0.46, y: 0.45, number: 2, diameter_cm: 400)
    petit = plant(@ciboulette, x: 0.55, y: 0.45, number: 3, diameter_cm: 60)
    # Le quatrième est enfant du PATCH : l'autre famille de marqueurs, dessinée
    # par l'autre branche de la vue — la capture montre donc les deux.
    plant(@noisetier, x: 0.66, y: 0.45, number: 4, diameter_cm: 500, parent: @patch)

    sign_in_as @user
    visit project_conception_editor_path(@design)

    # 8 m / 2 × 20 px/m = 80 ; 4 m → 40 ; 0,6 m → 6. Les trois tailles sont
    # celles du terrain, pas trois pastilles identiques.
    assert_selector "[data-marker-id='#{grand.id}'] circle[data-testid=marker-crown][r='80']"
    assert_selector "[data-marker-id='#{moyen.id}'] circle[data-testid=marker-crown][r='40']"
    assert_selector "[data-marker-id='#{petit.id}'] circle[data-testid=marker-crown][r='6']"
    # Chacun porte la couleur de SA strate (#1275), couronne comprise.
    assert_selector "[data-marker-id='#{grand.id}'] circle[data-testid=marker-crown].fill-strata-canopy"
    assert_selector "[data-marker-id='#{petit.id}'] circle[data-testid=marker-crown].fill-strata-herbaceous"

    # La couronne ne prend pas le pointeur : c'est le plant qu'on attrape.
    sous_le_houppier = <<~JS
      (() => { const c = document.querySelector("[data-marker-id='#{grand.id}'] circle[data-testid=marker-crown]");
        const r = c.getBoundingClientRect();
        const el = document.elementFromPoint(r.x + 4, r.y + r.height / 2);
        return el?.closest("[data-testid=marker-crown]") ? "houppier" : "pas le houppier" })()
    JS
    assert_equal "pas le houppier", page.evaluate_script(sous_le_houppier)

    page.save_screenshot("tmp/houppiers.png")
  end

  # LA SAISIE AU CLAVIER N'EST PAS PILOTÉE ICI, ET CE N'EST PAS UN CHOIX DE
  # CONFORT. Mesuré le 2026-09-20 sur cette page : sous Selenium, AUCUN champ de
  # l'éditeur Conception ne reçoit de frappe — ni le champ du houppier, ni le
  # champ « numéro » qui existe depuis F4, ni la recherche de la palette. Le
  # focus arrive bien sur l'élément (`document.activeElement` est le bon champ)
  # et sa valeur ne bouge pas. C'est la même famille que la doctrine du banc
  # déjà écrite pour cet écran (`conceptio_editor_test.rb` : les clics
  # synthétiques SVG sont perdus). La saisie est donc prouvée en INTÉGRATION
  # (`test/integration/conceptio_crown_test.rb`), et ce qui se prouve ici est ce
  # que seul un vrai navigateur sait dire : le rendu à l'échelle et le
  # hit-testing.
  test "reprendre la proposition écrit le défaut de la strate" do
    marker = plant(@noisetier, x: 0.4, y: 0.5, number: 1)

    sign_in_as @user
    visit project_conception_editor_path(@design, marker: marker.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=marker-panel]"
      # La scène EST calée : pas d'avertissement d'échelle dans le panneau.
      assert_no_selector "[data-testid=marker-diameter-uncalibrated]"
      find("[data-testid=marker-diameter-default]").click
    end

    # L'ÉCRITURE EST ASYNCHRONE : c'est le PLAN qui dit qu'elle a eu lieu. Le
    # défaut de la strate arbustive vaut 1,5 m, soit 15 px monde de rayon à
    # 20 px/m — et le cercle n'existait pas avant le clic. Lire la base tout de
    # suite, ce serait lire avant la requête (famille « lecture instantanée d'un
    # effet asynchrone » du registre du banc).
    assert_selector "[data-marker-id='#{marker.id}'] circle[data-testid=marker-crown][r='15']"
    assert_equal 150, marker.reload.recordable.reload.diameter_cm
  end
end
