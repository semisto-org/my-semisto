require "application_system_test_case"

# ISC-1387/1388 (#1326) — LA CARTE PUBLIQUE DANS UN VRAI NAVIGATEUR.
#
# Ce que seul le banc prouve : la fiche s'ouvre SANS rechargement, le zoom
# bouge vraiment la caméra, et en 390 px la page ne déborde pas latéralement.
# Le reste (ce qui fuit, ce qui répond 410) est prouvé en intégration.
#
# La page n'a AUCUNE session : on ne se connecte pas, on visite l'adresse.
class PublicPlanMapTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @design = Project.create!(hub: @hub, name: "Jardin-forêt de Beauvechain", kind: "design",
                              creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 30), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    species = Plant::Species.create!(latin_name: "Tilia cordata", common_names_fr: "Tilleul à petites feuilles",
                                     description: "Un grand arbre de la canopée, mellifère.", edible_rating: 3)
    item = PaletteItem.new(name: "Tilia cordata", common_name: "Tilleul à petites feuilles",
                           strata: "canopy", quantity: 1, harvest_months: [ 6 ], species_id: species.id)
    palette_root = @design.install_tool!(kind: "palette", name: "Palette", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: palette_root, recordable: item, title: "Tilleul")

    patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                               recordable: Patch.new(name: "Verger nord", color: "#5b5781",
                                                     vertices: [ [ 0.1, 0.1 ], [ 0.6, 0.1 ], [ 0.6, 0.6 ], [ 0.1, 0.6 ] ]),
                               title: "Verger nord")
    [ [ 0.25, 0.3, 12 ], [ 0.45, 0.45, 13 ], [ 0.35, 0.2, 14 ] ].each do |x, y, number|
      Recording.compose!(bucket: @design, creator: @user, parent: patch,
                         recordable: PlantMarker.new(x: x, y: y, number: number, palette_item_id: item.id), title: nil)
    end

    version = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                 recordable: DesignVersion.new(kind: "named", **DesignVersion.capture(@scene)),
                                 title: "V1 — avant plantation")
    @publication = PlanPublication.new(design_version: version.recordable, design_project_id: @design.id,
                                       slug: "jardin-foret-de-beauvechain", published_at: Time.current,
                                       settings: { "title" => "Le jardin-forêt de Beauvechain",
                                                   "intro" => "391 plants, 42 espèces — cliquez un numéro.",
                                                   "show_patches" => true, "show_background" => true })
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: @publication, title: @publication.display_title)
  end

  test "la carte s'ouvre sans session, et un clic sur un numéro ouvre la fiche EN PLACE" do
    visit "/plans/#{@publication.slug}"

    assert_selector "[data-testid=plan-title]", text: "Le jardin-forêt de Beauvechain"
    assert_selector "[data-testid=plan-marker-12]"
    assert_selector "[data-testid=plan-legend-canopy]"
    screenshot_fullpage("plan-public-carte")

    # L'identité de l'élément AVANT le clic : si la page rechargeait, le nœud
    # serait remplacé — c'est ce qui distingue « ouvert en place » de « navigué ».
    page.execute_script("document.querySelector('[data-testid=plan-title]').dataset.tn = 'temoin'")

    find("[data-testid=plan-marker-12]").click
    assert_selector "[data-testid=plant-sheet-12]"
    assert_text "Tilleul à petites feuilles"
    assert_text "Tilia cordata"
    assert_equal "temoin", page.evaluate_script("document.querySelector('[data-testid=plan-title]').dataset.tn"),
                 "la fiche doit s'ouvrir sans recharger la carte"
    screenshot_responsive("plan-public-fiche-plante")

    find("[data-testid=plant-close]").click
    assert_no_selector "[data-testid=plant-sheet-12]"
  end

  test "le zoom bouge vraiment la caméra, et le retour la remet" do
    visit "/plans/#{@publication.slug}"
    assert_selector "[data-testid=plan-marker-12]"

    departure = page.evaluate_script("document.querySelector('[data-public-plan-target=world]').getAttribute('transform')")
    find("[data-testid=plan-zoom-in]").click
    assert_not_equal departure,
                     page.evaluate_script("document.querySelector('[data-public-plan-target=world]').getAttribute('transform')"),
                     "le bouton + doit déplacer la caméra"

    find("[data-testid=plan-zoom-reset]").click
    assert_equal departure,
                 page.evaluate_script("document.querySelector('[data-public-plan-target=world]').getAttribute('transform')")
  end

  test "en 390 px, la carte tient dans la largeur et la fiche sort par le bas" do
    on_mobile do
      visit "/plans/#{@publication.slug}"
      assert_selector "[data-testid=plan-marker-12]"

      assert_equal 0, page.evaluate_script("window.scrollX"), "aucun débordement latéral"
      assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=,
                      page.evaluate_script("window.innerWidth") + 1

      find("[data-testid=plan-marker-12]").click
      assert_selector "[data-testid=plant-sheet-12]"
      assert_equal 0, page.evaluate_script("window.scrollX")
    end
  end
end
