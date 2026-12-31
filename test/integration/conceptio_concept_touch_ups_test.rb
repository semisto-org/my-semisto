require "test_helper"
require "vips"

# #1384 (ISC-1481→1490) — L'ONGLET CONCEPT, CE QUE LE SERVEUR EN DIT.
#
# Retour d'usage de Michael, 2026-09-26, en plaçant les plants de « Jardins
# d'ici » : un bug (la caméra repartait de zéro à chaque dépôt) et sept retouches.
# Ce banc lit ce que le serveur rend et répond — les réponses JSON des créations
# du canvas, le HTML servi du rail, de la bande basse et du panneau des
# paramètres, la liste blanche de la préférence neuve. Ce qui ne se voit que dans
# un navigateur (caméra, survol, hauteur, panneau collant) vit dans
# `test/system/conceptio_camera_on_drop_test.rb` et
# `test/system/conceptio_concept_touch_ups_test.rb`.
class ConceptioConceptTouchUpsTest < ActionDispatch::IntegrationTest
  JSON_HEADERS = { "Accept" => "application/json" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardins d'ici", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 22.5,
                                                        calibration: { "px_per_m" => 40 }),
                                title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)
    @noyer = compose(PaletteItem.new(name: "Juglans regia", common_name: "Noyer", strata: "canopy", quantity: 2))

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def compose(recordable, parent: nil)
    Recording.compose!(bucket: @design, creator: @user, parent: parent, recordable: recordable,
                       title: recordable.respond_to?(:display_name) ? recordable.display_name : nil)
  end

  def diffusions
    payloads = []
    stub_singleton(ActionCable.server, :broadcast, ->(channel, data) { payloads << [ channel, data ] }) { yield }
    payloads
  end

  def editor_of = get(project_conception_editor_path(@design))

  def add_background!(name)
    @scene.recordable.add_background!(
      { io: StringIO.new(Vips::Image.black(64, 36).new_from_image([ 120, 150, 90 ]).cast(:uchar)
                                   .copy(interpretation: :srgb).jpegsave_buffer),
        filename: "#{name.parameterize}.jpg", content_type: "image/jpeg" },
      name: name
    )
  end

  # ── ISC-1481 — la pose d'un plant répond en JSON, sans redirection ──────────

  test "ISC-1481 — poser un plant isolé en JSON : 201, le panneau à ouvrir, la même diffusion" do
    payloads = diffusions do
      assert_difference -> { PlantMarker.count }, 1 do
        post conception_plant_markers_path, headers: JSON_HEADERS,
             params: { concept_id: @scene.id, palette_item_id: @noyer.recordable.id, x: 0.4, y: 0.6 }
      end
    end

    assert_response :created
    plant = Recording.where(recordable_type: "PlantMarker").order(:id).last
    body = response.parsed_body
    assert_equal plant.id, body["id"]
    assert_equal conception_plant_marker_path(plant), body["url"], "le panneau qu'ouvrait `?marker=`"
    assert_equal I18n.t("conceptio.editor.toasts.isolated_placed", name: "Noyer"), body["notice"]
    assert_equal @scene.id, plant.parent_id, "la même action serveur : un sujet isolé, enfant de la scène"
    assert_equal [ "conception_#{@design.id}", { "kind" => "mutation" } ], payloads.last,
                 "les autres sessions ouvertes sur le design sont toujours averties"
  end

  test "ISC-1481 — sans JavaScript, la redirection d'hier tient" do
    post conception_plant_markers_path, params: { concept_id: @scene.id, palette_item_id: @noyer.recordable.id, x: 0.4, y: 0.6 }
    plant = Recording.where(recordable_type: "PlantMarker").order(:id).last
    assert_response :see_other
    assert_redirected_to project_conception_editor_path(@design, marker: plant.id)
  end

  test "ISC-1481 — un lecteur est refusé en JSON, avec le message à afficher" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    assert_no_difference -> { PlantMarker.count } do
      post conception_plant_markers_path, headers: JSON_HEADERS,
           params: { concept_id: @scene.id, palette_item_id: @noyer.recordable.id, x: 0.4, y: 0.6 }
    end
    assert_response :forbidden
    assert response.parsed_body["error"].present?, "le refus dit ce qu'il refuse"
  end

  # ── ISC-1482 — patch, élément, commentaire : même réponse ─────────────────

  test "ISC-1482 — fermer un tracé de patch en JSON rend l'identifiant à sélectionner" do
    assert_difference -> { Patch.count }, 1 do
      post conception_patches_path, headers: JSON_HEADERS,
           params: { concept_id: @scene.id, patch: { vertices: [ [ 0.1, 0.1 ], [ 0.3, 0.1 ], [ 0.2, 0.3 ] ].to_json } }
    end
    assert_response :created
    assert_equal Patch.last.recording.id, response.parsed_body["id"]
    assert_equal I18n.t("conceptio.editor.toasts.patch_created"), response.parsed_body["notice"]
  end

  test "ISC-1482 — un tracé invalide est refusé en JSON avec le message d'hier" do
    assert_no_difference -> { Patch.count } do
      post conception_patches_path, headers: JSON_HEADERS,
           params: { concept_id: @scene.id, patch: { vertices: [ [ 0.1, 0.1 ] ].to_json } }
    end
    assert_response :unprocessable_content
    assert_equal I18n.t("conceptio.editor.toasts.invalid_shape"), response.parsed_body["error"]
  end

  test "ISC-1482 — poser un élément en JSON rend son panneau" do
    assert_difference -> { CanvasFeature.count }, 1 do
      post conception_canvas_features_path, headers: JSON_HEADERS,
           params: { concept_id: @scene.id, canvas_feature: { kind: "animal", points: [ [ 0.5, 0.5 ] ].to_json } }
    end
    assert_response :created
    wildlife = CanvasFeature.last.recording
    assert_equal conception_canvas_feature_path(wildlife), response.parsed_body["url"]
  end

  test "ISC-1482 — poser un commentaire en JSON rend son fil, et la redirection HTML reste" do
    post conception_annotations_path, headers: JSON_HEADERS,
         params: { concept_id: @scene.id, annotation: { body: "Le noyer ici ?", x: "0.4", y: "0.3" } }
    assert_response :created
    thread = Annotation.last.recording
    assert_equal conception_annotation_path(thread), response.parsed_body["url"]

    post conception_annotations_path, params: { concept_id: @scene.id, annotation: { body: "Et là ?", x: "0.5", y: "0.3" } }
    assert_redirected_to project_conception_editor_path(@design, annotation: Annotation.last.recording.id)
  end

  test "ISC-1481/1482 — les formulaires cachés du canvas sont interceptés par le contrôleur" do
    editor_of
    %w[patch marker feature annotation].each do |kind|
      assert_select "form[data-canvas-create=#{kind}][data-action='submit->concept-canvas#submitCanvasForm'][data-turbo=false]",
                    1, "#{kind} : intercepté en JS, natif sans JS"
    end
  end

  # ── ISC-1483 — la liste des calques se replie seule ───────────────────────

  test "ISC-1483 — `ui.layers` entre dans la liste blanche, et rien d'autre" do
    assert_equal({ "ui" => { "layers" => "collapsed" } },
                 ConceptioLayerPreferences.sanitize({ "ui" => { "layers" => "collapsed" } }))
    assert_equal({ "ui" => { "rail" => "open", "layers" => "open" } },
                 ConceptioLayerPreferences.sanitize({ "ui" => { "rail" => "open", "layers" => "open" } }))
    assert_empty ConceptioLayerPreferences.sanitize({ "ui" => { "layers" => "banane" } })
    assert_not_predicate ConceptioLayerPreferences.new({}), :layers_collapsed?, "ouvert par défaut"
  end

  test "ISC-1483 — le repli se range par utilisateur et par design, et arrive rendu" do
    patch conception_layer_preferences_path, params: { concept_id: @scene.id, preferences: { ui: { layers: "collapsed" } } }
    assert_response :no_content
    assert_equal({ "layers" => "collapsed" }, @user.reload.view_preference("conceptio:layers:#{@design.id}")["ui"])

    editor_of
    assert_select "[data-testid=waspa-layer-list][class=?]", ConceptioHelper::WASPA_LAYER_LIST_COLLAPSED
    assert_select "[data-testid=waspa-layers-toggle][aria-expanded=false][aria-controls=cn-waspa-layer-list]"
    assert_select "[data-testid=waspa-layers-toggle][aria-label=?]", I18n.t("conceptio.editor.layers_expand")
    # Le rail, lui, reste ouvert : deux replis indépendants.
    assert_select "aside#cn-rail[class=?]", ConceptioHelper::RAIL_ASIDE_OPEN
    # `data-testid=waspa-layers` reste sur l'aside : l'immersion et l'offline le visent.
    assert_select "aside#cn-rail[data-testid=waspa-layers]"

    other = Project.create!(hub: @hub, name: "Autre chantier", kind: "design", creator: @user, access: "all_access")
    scene = Recording.compose!(bucket: other, creator: @user, recordable: Concept.new, title: "Concept")
    Tool.create!(project: other, kind: "plan", root_recording: scene, position: 99)
    get project_conception_editor_path(other)
    assert_select "[data-testid=waspa-layer-list][class=?]", ConceptioHelper::WASPA_LAYER_LIST_OPEN
  end

  # ── ISC-1484 / ISC-1485 — le rail palette ─────────────────────────────────

  test "ISC-1484 — « glisse sur le plan » a disparu, sa clé aussi" do
    editor_of
    assert_not_includes response.body, "glisse sur le plan"
    assert_not I18n.exists?("conceptio.editor.palette_rail.hint", :fr)
  end

  test "ISC-1485 — le nom latin est à la couleur du nom commun ; une ligne complète reste atténuée" do
    cassis = compose(PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub", quantity: 1))
    compose(PlantMarker.new(x: 0.5, y: 0.5, number: 1, palette_item_id: cassis.recordable.id), parent: @scene)

    editor_of
    latin = css_select("[data-testid=rail-latin-#{@noyer.recordable.id}]").first
    classes = latin["class"].split
    assert_includes classes, "text-loam-700"
    assert_includes classes, "italic"
    assert_includes classes, "text-xs" # plancher 13 px (redesign 2026-10-24)
    assert_not_includes classes, "text-loam-400"
    assert_select "#rail-item-#{cassis.recordable.id} [data-testid=rail-latin-#{cassis.recordable.id}]" do |el|
      assert_includes el.first.ancestors.map { |a| a["class"].to_s }.join(" "), "opacity-60"
    end
  end

  # ── ISC-1486 — le bouton Commentaires ─────────────────────────────────────

  test "ISC-1486 — le bouton Commentaires : une icône, un nom accessible, une pastille, aucun emoji" do
    editor_of
    assert_select "[data-testid=annotations-button][aria-label=?][title=?]", "Commentaires", "Commentaires"
    assert_select "[data-testid=annotations-button] [data-testid=annotations-count]", false
    assert_not_includes css_select("[data-testid=annotations-button]").first.to_html, "💬"

    compose(Annotation.new(body: "Ici ?", x: 0.3, y: 0.3), parent: @scene)
    compose(Annotation.new(body: "Et là ?", x: 0.5, y: 0.3), parent: @scene)
    editor_of
    assert_select "[data-testid=annotations-button][aria-label=?]", "Commentaires · 2"
    assert_select "[data-testid=annotations-button] [data-testid=annotations-count]", text: "2"
    assert_select "[data-testid=annotations-button] svg path", 2, "deux bulles (Lucide messages-square)"
    assert_select "[data-testid=tool-comment] svg path", 1, "l'outil qui POSE un commentaire garde sa bulle seule"
  end

  # ── ISC-1487 — la bande basse ─────────────────────────────────────────────

  test "ISC-1487 — cinq pastilles d'icône, libellé plié, nom accessible, états visibles au repos" do
    compose(SketchLayer.new(name: "Relevé", strokes: []), parent: @scene)
    editor_of
    { "band-pill-data-layers" => "conceptio.editor.data_layers.title", "band-pill-sketch" => "conceptio.editor.sketch.panel_title",
      "band-pill-survey" => "conceptio.editor.survey.title", "band-pill-view-settings" => "conceptio.editor.view_settings.title" }.each do |badge, key|
      assert_select "summary[data-testid=#{badge}][aria-label=?]", I18n.t(key)
      assert_select "summary[data-testid=#{badge}] > svg", 1, "#{badge} : une icône"
      assert_select "summary[data-testid=#{badge}] > [data-band-label][class=?]", ConceptioHelper::STRIP_LABEL
    end
    assert_select "[data-testid=offline-toggle][aria-label=?]", I18n.t("conceptio.editor.offline.button_off")
    assert_select "[data-testid=offline-toggle] [data-band-label][data-offline-label]"
    assert_select "[data-testid=offline-toggle] svg[data-offline-icon=off]"
    assert_select "[data-testid=band-pill-data-layers] [data-band-label] [data-testid=walonmap-badge]", text: "WalOnMap"
    assert_select "[data-testid=band-pill-sketch] > [data-testid=sketch-count]", text: "1"
    %w[motion-reduce:transition-none duration-200 ease-out group-hover:max-w-64 group-focus-visible:max-w-64].each do |c|
      assert_includes ConceptioHelper::STRIP_LABEL.split, c
    end
  end

  # ── ISC-1488 — les fonds dans les paramètres ──────────────────────────────

  test "ISC-1488 — les fonds quittent le rail pour la tête de « Paramètres de la vue », un seul ajout" do
    a = add_background!("Drone automne")
    add_background!("Drone été")
    editor_of
    assert_select "aside#cn-rail [data-testid=backgrounds]", false
    assert_select "[data-canvas-panel=view-settings] > [data-testid=backgrounds]", 1
    assert_select "[data-canvas-panel=view-settings] [data-testid=background-row-#{a.id}]"
    assert_select "[data-testid=background-add]", 1
    assert_select "[data-testid=background-upload]", false
    assert_select "[data-testid=background-add] [data-testid=background-add-body]",
                  text: I18n.t("conceptio.editor.background_replace_body")
    assert_select "[data-testid=background-add] [data-testid=replace-keeps-scale]"
    # Ce qui écrit se déclare, pour le mode offline.
    %W[background-menu-#{a.id} background-add orientation-panel scale-section].each do |writing|
      assert_select "[data-testid=#{writing}][data-offline-hide]", 1, "#{writing} s'efface hors ligne"
    end
    assert_select "[data-canvas-panel=view-settings] p", text: I18n.t("conceptio.editor.view_settings.subtitle")
    assert_not I18n.exists?("conceptio.editor.background_replace", :fr)
    assert_not I18n.exists?("conceptio.editor.background_add", :fr)
  end

  test "ISC-1488 — un lecteur choisit son fond dans le panneau, sans menu ni ajout" do
    a = add_background!("Drone automne")
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    editor_of
    assert_select "[data-canvas-panel=view-settings] [data-testid=background-choose-#{a.id}]"
    assert_select "[data-testid=background-menu-#{a.id}]", false
    assert_select "[data-testid=background-add]", false
  end

  # ── ISC-1489 / ISC-1490 — le panneau de pose ──────────────────────────────

  test "ISC-1489/1490 — la pose avance d'un mètre ; son panneau se déclare collant" do
    add_background!("Drone automne")
    editor_of
    %w[pose-offset--1-0 pose-offset-1-0 pose-offset-0--1 pose-offset-0-1].each do |id|
      assert_select "[data-testid=#{id}]", 1
    end
    assert_select "[data-testid=pose-offset-5-0]", false
    assert_select "[data-canvas-panel=background-pose][data-panel-sticky][data-panel-dismiss=closePosePanel]", 1
    assert_select "[data-canvas-panel][data-panel-sticky]", 1, "un seul panneau collant : les autres gardent #1193"
  end
end
