require "test_helper"

# F1 + F4 (retours d'usage de Michael, 2026-08-12) — LES SUJETS ISOLÉS.
#
# « Il semble que les plantes de la palette ne peuvent être insérées que dans
# des patches. Mais en réalité, il y a des éléments isolés, qui doivent pouvoir
# être placés sur le plan sans qu'ils se trouvent dans un patch. »
#
# Le risque n'était pas le modèle (`plant_markers.palette_item_id` existait
# déjà) : c'était l'ADDITION. Onze surfaces comptaient les plants chacune de
# leur côté, toutes depuis les seules lignes de composition. Ce banc tient donc
# d'abord la centralisation (`PlantedQuantities`), surface par surface — c'est
# la garde qui empêche de rejouer le devis à 12 cassissiers pour un plan qui en
# compose 300 — puis le geste et le panneau (F4).
class ConceptioIsolatedSubjectsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")
    # Scène calée : 40 m de large pour 1600 px de monde → les surfaces existent.
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 22.5,
                                                        calibration: { "px_per_m" => 40 }),
                                title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    @noyer = compose(PaletteItem.new(name: "Juglans regia", common_name: "Noyer", strata: "canopy", unit_price_cents: 4500))
    @cassis = compose(PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub", unit_price_cents: 900))

    @patch = compose(Patch.new(name: "Verger nord", vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ], [ 0.1, 0.4 ] ]), parent: @scene)
    @ligne = compose(PatchItem.new(palette_item: @cassis.recordable, quantity: 12), parent: @patch)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def compose(recordable, parent: nil)
    Recording.compose!(bucket: @design, creator: @user, parent: parent, recordable: recordable,
                       title: recordable.respond_to?(:display_name) ? recordable.display_name : nil)
  end

  def place_isolated(item = @noyer, x: 0.8, y: 0.2)
    post conception_plant_markers_path, params: {
      concept_id: @scene.id, palette_item_id: item.recordable.id, x: x, y: y
    }
    Recording.where(recordable_type: "PlantMarker").order(:id).last
  end

  # ── Le geste ─────────────────────────────────────────────────────────────
  test "dropping a specimen outside any patch composes an isolated subject" do
    assert_difference -> { PlantMarker.count }, 1 do
      place_isolated
    end

    marker = Recording.where(recordable_type: "PlantMarker").order(:id).last
    assert_equal @scene.id, marker.parent_id, "le parent est la SCÈNE, pas un patch"
    assert_equal @noyer.recordable.id, marker.recordable.palette_item_id
    assert_equal 0.8, marker.recordable.x.to_f
    assert marker.recordable.isolated?
    assert_response :see_other
    assert_redirected_to project_conception_editor_path(@design, marker: marker.id)
  end

  test "an isolated subject takes the next free number of the plan, patches included" do
    @patch.recordable.seed_markers!(palette_item: @cassis.recordable, count: 3, creator: @user)
    highest = PlantMarker.joins(:recording).where(recordings: { bucket_id: @design.id }).maximum(:number)

    marker = place_isolated

    assert_equal highest + 1, marker.recordable.number,
                 "les numéros courent sur LE PLAN — c'est un plan de plantation, pas deux"
  end

  test "the drop point is clamped to the scene" do
    marker = place_isolated(x: 1.4, y: -0.2)

    assert_equal 1.0, marker.recordable.x.to_f
    assert_equal 0.0, marker.recordable.y.to_f
  end

  test "a reader cannot place an isolated subject" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    assert_no_difference -> { PlantMarker.count } do
      place_isolated
    end
  end

  # ── L'addition unique ────────────────────────────────────────────────────
  test "PlantedQuantities adds composition and isolated subjects, and keeps them apart" do
    3.times { |i| place_isolated(@noyer, x: 0.7 + (i * 0.05), y: 0.2) }
    place_isolated(@cassis, x: 0.9, y: 0.9)

    q = PlantedQuantities.for(@design.reload)

    assert_equal 12, q.composed_for(@cassis.recordable.id)
    assert_equal 1, q.isolated_for(@cassis.recordable.id)
    assert_equal 13, q.total_for(@cassis.recordable.id)
    assert_equal 3, q.total_for(@noyer.recordable.id), "un sujet isolé compte un plant, un pour un"
    assert_equal 12, q.composed_total
    assert_equal 4, q.isolated_total
    assert_equal 16, q.total
    assert_equal 2, q.palette_item_ids.size
  end

  test "a scene marker without a specimen is drawn but never counted" do
    compose(PlantMarker.new(x: 0.5, y: 0.5, number: 99, species_name: "Vieux pommier repéré"), parent: @scene)

    q = PlantedQuantities.for(@design.reload)

    assert_equal 12, q.total, "on ne sait pas quelle plante c'est : un total faux vaut moins qu'un total incomplet"
    assert_equal 1, q.unlinked_marker_count
  end

  test "the eleven surfaces read the SAME addition" do
    2.times { |i| place_isolated(@noyer, x: 0.7 + (i * 0.05), y: 0.2) }
    total = PlantedQuantities.for(@design.reload).total
    assert_equal 14, total

    # 1. la page de l'outil « Conception »
    get conception_tool_path(@design, creator: @user)
    assert_select "[data-testid=plants-total]", text: "14"

    # 2. le tableau de bord des patches (KPI + ligne isolés + total)
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=kpi-plants] span", text: "14"
    assert_select "[data-testid=isolated-row]" do
      assert_select "td", text: "2"
    end
    assert_select "[data-testid=patches-total] td", text: "14"

    # 3. la vue Quantités de la palette
    get project_conception_editor_path(@design, tab: "palette", view: "quantities")
    assert_select "[data-testid=assigned-quantity-#{@noyer.id}]", text: /2/
    assert_select "[data-testid=isolated-share-#{@noyer.id}]", text: /2 isolés/

    # 4. l'export palette (vue Quantités)
    get project_palette_export_path(@design, format: :csv, view: "quantities")
    assert_match(/Noyer.*;2|Noyer[^\n]*,2/, response.body)

    # 5. l'export « liste de plantation »
    get project_planting_export_path(@design, format: :csv)
    assert_match "Sujets isolés", response.body
    assert_match "Noyer", response.body

    # 6. le suivi du jardin (« au plan »)
    get project_follow_up_path(@design)
    assert_select "body", text: /14/

    # 7. le devis pré-rempli depuis la palette
    get new_project_quote_path(@design, from: "palette")
    assert_select "[data-testid=proposed-lines] input[value=?]", "Noyer (Juglans regia)"
  end

  test "the quote proposes the isolated subjects at their real count" do
    2.times { |i| place_isolated(@noyer, x: 0.7 + (i * 0.05), y: 0.2) }

    get new_project_quote_path(@design, from: "palette")

    # Un arbre posé hors patch se chiffre comme les autres — sinon le devis
    # part en dessous du chantier, le défaut le plus cher de la passe designer.
    # Les lignes proposées vivent dans les CHAMPS du formulaire (elles restent
    # révisables) : c'est leur `value` qui porte la quantité, pas le texte.
    assert_select "[data-testid=proposed-lines]" do
      assert_select "input[value=?]", "Noyer (Juglans regia)"
      assert_select "input[value=?]", "Cassissier (Ribes nigrum)"
      assert_select "input[value='12']", 1, "les cassissiers composés"
      assert_select "input[value='2']", 1, "les noyers posés isolément"
    end
  end

  # ── #1275 : le plan dit la strate ────────────────────────────────────────
  #
  # « Le cercle est coloré, et je remarque qu'il est toujours vert alors qu'il
  # devrait être de la couleur de la strate » (Michael, 2026-09-19, après la
  # visio avec Gaëtan). Le plan peignait tous les plants au vert du calque
  # Plantes ; la palette, elle, code déjà chaque strate. Le banc tient les DEUX
  # familles de plants — le sujet isolé et celui d'un patch — plus la retombée.
  test "a plant circle wears its strata colour, on the plan as in the palette" do
    canopee = place_isolated(@noyer, x: 0.8, y: 0.2)
    ciboulette = compose(PaletteItem.new(name: "Allium schoenoprasum", common_name: "Ciboulette",
                                         strata: "herbaceous", unit_price_cents: 200))
    herbacee = place_isolated(ciboulette, x: 0.7, y: 0.7)
    # Un plant SANS item de palette : l'espèce est encore du texte libre.
    libre = compose(PlantMarker.new(x: 0.5, y: 0.9, species_name: "à identifier"), parent: @scene)
    # Et un plant enfant d'un patch : l'autre chemin de rendu.
    dans_patch = compose(PlantMarker.new(x: 0.2, y: 0.2, palette_item: @cassis.recordable), parent: @patch)

    get project_conception_editor_path(@design)
    assert_response :success

    assert_select "[data-marker-id=#{canopee.id}] circle.fill-strata-canopy", 1
    assert_select "[data-marker-id=#{canopee.id}] circle.stroke-strata-canopy", 1,
                  "l'anneau du sujet isolé suit la même strate que son disque"
    assert_select "[data-marker-id=#{herbacee.id}] circle.fill-strata-herbaceous", 1,
                  "la ciboulette est orange sur le plan comme dans la palette"
    assert_select "[data-marker-id=#{dans_patch.id}] circle.fill-strata-shrub", 1,
                  "un plant composé dans un patch porte AUSSI sa strate"
    assert_select "[data-marker-id=#{libre.id}] circle.fill-waspa-plants", 1,
                  "sans palette, pas de strate : on retombe sur le vert du calque"
  end

  # ── #1320 : LE RAIL DIT PRÉVU / POSÉ / RESTE ─────────────────────────────
  #
  # « Sur la page Conception, lorsqu'il glisse une espèce de la palette sur le
  # plan, la liste doit lui permettre de voir si tous les spécimens prévus ont
  # été placés ou s'il en reste (et alors, combien). Mais il peut en placer plus
  # que ce qui était prévu, auquel cas un indicateur visuel lui indique le
  # dépassement » (Michael, 2026-09-19, après la visio avec Gaëtan — qui doit
  # recenser ~400 plants à Beauvechain en glissant la palette sur le plan).
  #
  # Le piège est déjà en décor ici : `@ligne` est un `PatchItem` de quantité 12
  # sur le cassissier. Ce 12 est une INTENTION DE SURFACE, pas des ronds sur le
  # plan — le posé n'a pas le droit de le voir.

  # ISC-1367 — une source unique pour « posé ».
  test "placed_by_item counts the ROUNDS on the plan, patch children included" do
    2.times { |i| place_isolated(@cassis, x: 0.85, y: 0.8 + (i * 0.05)) }
    @patch.recordable.seed_markers!(palette_item: @cassis.recordable, count: 3, creator: @user)

    q = PlantedQuantities.for(@design.reload)

    assert_equal 5, q.placed_for(@cassis.recordable.id),
                 "2 isolés + 3 dans un patch = 5 : un marqueur dans un patch compte autant qu'un isolé"
    assert_equal 12, q.composed_for(@cassis.recordable.id),
                 "la ligne de composition reste une intention de surface — le posé ne la voit pas"
    assert_equal 5, q.placed_total
    assert_equal({ @cassis.recordable.id => 5 }, q.placed_by_item)
  end

  test "a trashed marker stops counting as placed" do
    marker = place_isolated(@cassis, x: 0.85, y: 0.85)
    assert_equal 1, PlantedQuantities.for(@design.reload).placed_for(@cassis.recordable.id)

    marker.trash!

    assert_equal 0, PlantedQuantities.for(@design.reload).placed_for(@cassis.recordable.id)
  end

  test "a marker without a specimen is never placed, it is named apart" do
    compose(PlantMarker.new(x: 0.5, y: 0.5, number: 77, species_name: "Vieux pommier repéré"), parent: @scene)

    q = PlantedQuantities.for(@design.reload)

    assert_equal 0, q.placed_total
    assert_equal 1, q.unlinked_marker_count
  end

  # ISC-1368 — chaque ligne du rail dit prévu / posé / reste.
  test "each rail row carries its count and names its state" do
    @cassis.recordable.update!(quantity: 5)
    @noyer.recordable.update!(quantity: 2)
    ciboulette = compose(PaletteItem.new(name: "Allium schoenoprasum", common_name: "Ciboulette",
                                         strata: "herbaceous", unit_price_cents: 200, quantity: 1))

    @patch.recordable.seed_markers!(palette_item: @cassis.recordable, count: 3, creator: @user)  # 3 / 5 → reste
    2.times { |i| place_isolated(@noyer, x: 0.7 + (i * 0.05), y: 0.2) }                          # 2 / 2 → complet
    2.times { |i| place_isolated(ciboulette, x: 0.6 + (i * 0.05), y: 0.6) }                      # 2 / 1 → dépassement

    get project_conception_editor_path(@design)
    assert_response :success

    assert_select "[data-testid=rail-count-#{@cassis.recordable.id}]", text: "3 / 5"
    assert_select "[data-rail-row][data-palette-item-id=#{@cassis.recordable.id}][data-rail-state=pending]"
    assert_select "[data-testid=rail-hint-#{@cassis.recordable.id}]", text: "2 à placer"

    assert_select "[data-testid=rail-count-#{@noyer.recordable.id}]", text: "2 / 2"
    assert_select "[data-rail-row][data-palette-item-id=#{@noyer.recordable.id}][data-rail-state=complete]"
    # Complète, mais TOUJOURS glissable et cliquable : le terrain a raison de la liste.
    assert_select "[data-rail-row][data-palette-item-id=#{@noyer.recordable.id}][draggable=true]"
    assert_select "[data-testid=rail-add-#{@noyer.recordable.id}]:not([disabled])"

    assert_select "[data-testid=rail-count-#{ciboulette.recordable.id}]", text: "2 / 1"
    assert_select "[data-rail-row][data-palette-item-id=#{ciboulette.recordable.id}][data-rail-state=over]"
    assert_select "[data-testid=rail-hint-#{ciboulette.recordable.id}]", text: "1 de plus que prévu"
    # Le dépassement se SIGNALE en ambre, par les tokens — jamais une couleur en dur.
    assert_select "[data-testid=rail-count-#{ciboulette.recordable.id}].text-amber-700"
  end

  test "an item at the default quantity of 1 follows the same rules" do
    assert_equal 1, @noyer.recordable.quantity, "le défaut de la colonne"

    get project_conception_editor_path(@design)
    assert_select "[data-testid=rail-count-#{@noyer.recordable.id}]", text: "0 / 1"
    assert_select "[data-rail-row][data-palette-item-id=#{@noyer.recordable.id}][data-rail-state=pending]"

    place_isolated(@noyer)

    get project_conception_editor_path(@design)
    assert_select "[data-testid=rail-count-#{@noyer.recordable.id}]", text: "1 / 1"
    assert_select "[data-rail-row][data-palette-item-id=#{@noyer.recordable.id}][data-rail-state=complete]"
  end

  # ISC-1369 — le total en tête du rail.
  test "the rail header totals the placed over the planned, and names the unlinked" do
    @cassis.recordable.update!(quantity: 5)
    @noyer.recordable.update!(quantity: 3)
    @patch.recordable.seed_markers!(palette_item: @cassis.recordable, count: 3, creator: @user)
    place_isolated(@noyer)

    get project_conception_editor_path(@design)
    assert_select "[data-testid=rail-total]", text: "4 / 8 posés"
    assert_select "[data-testid=rail-unlinked]", count: 0

    compose(PlantMarker.new(x: 0.5, y: 0.5, number: 88, species_name: "à identifier"), parent: @scene)

    get project_conception_editor_path(@design)
    assert_select "[data-testid=rail-unlinked]", text: "+ 1 sans specimen"
  end

  # ISC-1370 — ne voir que ce qu'il reste à placer.
  test "the rail offers a pending-only toggle next to its search" do
    get project_conception_editor_path(@design)

    assert_select "[data-testid=palette-rail-search]"
    assert_select "[data-testid=rail-filter-pending][aria-pressed=false]", text: "À placer"
  end

  # ISC-1371 — le compteur suit le plan.
  #
  # Relevé dans les contrôleurs AVANT d'écrire (et non supposé) : TOUS les
  # chemins qui changent le nombre de marqueurs d'un item répondent par une
  # redirection vers l'éditeur — `PlantMarkersController#create` (« placer les
  # n »), `#create_isolated` (glisser-déposer hors patch et « + » sans patch),
  # `#destroy` (panneau du plant), `#destroy_all` et `VersionsController#restore`.
  # Le rechargement est donc l'unique chemin, et le compteur est juste par
  # construction : pas de `turbo_stream` à écrire, pas de seconde vérité à tenir.
  # Le « + » AVEC patch sélectionné, lui, compose un `PatchItem` et ne pose aucun
  # marqueur : il n'a rien à mettre à jour, et c'est exactement le piège du 12.
  test "placing and removing plants moves the rail count and the header total" do
    @cassis.recordable.update!(quantity: 5)
    @noyer.recordable.update!(quantity: 1)

    marker = place_isolated(@cassis, x: 0.85, y: 0.85)
    assert_redirected_to project_conception_editor_path(@design, marker: marker.id)

    get project_conception_editor_path(@design)
    assert_select "[data-testid=rail-count-#{@cassis.recordable.id}]", text: "1 / 5"
    assert_select "[data-testid=rail-total]", text: "1 / 6 posés"

    # « Placer les n » d'une ligne de composition : des marqueurs ENFANTS de
    # patch — eux aussi comptés, et le chemin redirige lui aussi vers l'éditeur.
    post conception_plant_markers_path, params: {
      patch_recording_id: @patch.id, palette_item_id: @cassis.recordable.id
    }
    assert_redirected_to project_conception_editor_path(@design, selected: @patch.id, zoom: 1)
    poses = Recording.active.where(parent_id: @patch.id, recordable_type: "PlantMarker")
                     .preload(:recordable).count { |r| r.recordable.palette_item_id == @cassis.recordable.id }
    assert_operator poses, :>, 5, "la ligne prévoit 12 plants : on est au-delà du prévu de palette"

    get project_conception_editor_path(@design)
    assert_select "[data-testid=rail-count-#{@cassis.recordable.id}]", text: "#{poses + 1} / 5"
    assert_select "[data-rail-row][data-palette-item-id=#{@cassis.recordable.id}][data-rail-state=over]"

    delete conception_plant_marker_path(marker)
    assert_redirected_to project_conception_editor_path(@design)

    get project_conception_editor_path(@design)
    assert_select "[data-testid=rail-count-#{@cassis.recordable.id}]", text: "#{poses} / 5"
  end

  # ── F4 : le panneau d'un plant ───────────────────────────────────────────
  test "the plan carries the isolated subject as a live marker, not decor" do
    marker = place_isolated

    get project_conception_editor_path(@design)
    # Le sujet isolé porte son URL : il s'ouvre et se déplace comme un plant de patch.
    assert_select "[data-marker-id=#{marker.id}][data-isolated=true][data-url=?]",
                  conception_plant_marker_path(marker)
  end

  test "the marker panel carries the specimen, the number and its duplicates" do
    marker = place_isolated

    get conception_plant_marker_path(marker)
    assert_response :success
    assert_select "[data-testid=marker-panel]"
    assert_select "[data-testid=marker-species]", text: "Noyer"
    assert_select "[data-testid=marker-number-duplicate]", count: 0

    patch conception_plant_marker_path(marker), params: { plant_marker: { number: 42 } }
    assert_response :see_other
    assert_equal 42, marker.reload.recordable.reload.number

    # Un second plant au même numéro : on le DIT, on ne le refuse pas.
    autre = place_isolated(@cassis, x: 0.6, y: 0.6)
    patch conception_plant_marker_path(autre), params: { plant_marker: { number: 42 } }
    get conception_plant_marker_path(autre)
    assert_select "[data-testid=marker-number-duplicate]"
  end

  test "a number must be a positive integer, or nothing" do
    marker = place_isolated

    patch conception_plant_marker_path(marker), params: { plant_marker: { number: -3 } }
    assert_not_equal(-3, marker.reload.recordable.reload.number)

    patch conception_plant_marker_path(marker), params: { plant_marker: { number: "" } }
    assert_nil marker.reload.recordable.reload.number
  end

  test "removing a plant from the panel sends it to the trash" do
    marker = place_isolated

    assert_no_difference -> { PlantMarker.count } do
      delete conception_plant_marker_path(marker)
    end

    assert_equal "trashed", marker.reload.status
    assert_equal 12, PlantedQuantities.for(@design.reload).total
  end

  test "the drag of an isolated subject still saves in silence" do
    marker = place_isolated

    patch conception_plant_marker_path(marker), params: { plant_marker: { x: 0.33, y: 0.44 } }, as: :json

    assert_response :ok
    assert_equal 0.33, marker.reload.recordable.reload.x.to_f
  end
end
