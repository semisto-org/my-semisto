require "test_helper"

# #752 — LE DÉPÔT D'UN ARPENTAGE. Le navigateur rend ses points GPS BRUTS, en
# WGS84 ; c'est le serveur qui projette (`Lambert72` exact, jamais l'affine
# servie à l'écran) et compose le calque. Le résultat est un `SketchLayer` de
# genre `track` — un croquis comme un autre, avec l'œil, le renommage, la gomme
# et la corbeille des autres, sans une ligne d'architecture parallèle.
class ConceptioSurveysTest < ActionDispatch::IntegrationTest
  LAT = 50.3283
  LON = 4.8813
  WIDTH_M = 400.0
  HEIGHT_M = 225.0

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design",
                              creator: @user, access: "all_access")
    @anchor_x, @anchor_y = Lambert72.from_wgs84(lat: LAT, lon: LON)
    @scene = Recording.compose!(
      bucket: @design, creator: @user, title: "Concept",
      recordable: Concept.new(width_m: WIDTH_M, height_m: HEIGHT_M,
                              geo: { "anchor" => { "x" => @anchor_x, "y" => @anchor_y },
                                     "grid" => [ [ 100.0, 101.0 ], [ 102.0, 103.0 ] ] })
    )
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Une marche connue : `metres` pas d'un mètre vers l'est, un par seconde.
  def walk(metres, accuracy: 5.0)
    (0...metres).map do |i|
      lat, lon = GeoAffine.wgs84_of(@anchor_x + i, @anchor_y)
      { lat: lat, lon: lon, accuracy: accuracy, at: (1_757_000_000 + i) * 1000 }
    end
  end

  def deposit(points, concept_id: @scene.id)
    post conception_surveys_path,
         params: { concept_id: concept_id, points: points }.to_json,
         headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
  end

  def last_layer = Recording.where(recordable_type: "SketchLayer").order(:id).last

  test "a walk becomes a track layer, named for its date and time, hung off the concept" do
    assert_difference -> { Recording.where(recordable_type: "SketchLayer").count }, 1 do
      deposit(walk(40))
    end

    assert_response :created
    layer = last_layer
    assert_equal @scene.id, layer.parent_id, "le calque est un enfant spine du concept"
    assert_equal "track", layer.recordable.kind
    assert_match(/\AArpentage \d{2}\/\d{2}\/\d{4} \d{2}:\d{2}\z/, layer.recordable.name)
    assert_equal layer.recordable.name, layer.title, "le titre de la spine porte le calque"

    body = JSON.parse(response.body)
    assert_equal layer.id, body["id"]
    assert_equal 40, body["points"]
    assert_in_delta 39.0, body["length_m"], 0.5
  end

  test "the geometry stored is the server's own projection, in scene fractions" do
    deposit(walk(40))

    stroke = last_layer.recordable.strokes.first
    assert_equal "pen", stroke["tool"]
    assert_equal 2, stroke["points"].size, "la droite est simplifiée à ses extrémités"
    # Départ à l'ancrage (le centre), arrivée 39 m à l'est.
    assert_in_delta 0.5, stroke["points"].first[0], 1e-3
    assert_in_delta 0.5, stroke["points"].first[1], 1e-3
    assert_in_delta 0.5 + 39 / WIDTH_M, stroke["points"].last[0], 1e-3
    # Des FLOTTANTS, pas des chaînes : un BigDecimal en jsonb ressort en texte
    # et le navigateur rendrait NaN.
    stroke["points"].flatten.each { |c| assert_kind_of Float, c }
  end

  test "the layer it composes is a plain sketch layer — nothing parallel" do
    deposit(walk(40))
    layer = last_layer

    assert_equal @design.id, layer.bucket_id
    assert_equal "active", layer.status, "il vit dans la spine du projet, pas à côté"
    assert_equal "created", layer.events.order(:id).last.action
    # Renommage et retrait passent par les gestes EXISTANTS des croquis.
    patch conception_sketch_layer_path(layer), params: { sketch_layer: { name: "Chemin du verger" } }
    assert_equal "Chemin du verger", layer.recordable.reload.name

    delete conception_sketch_layer_path(layer)
    assert_equal "trashed", layer.reload.status
  end

  test "a survey too short to be a walk creates nothing and says so" do
    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      deposit(walk(9))
    end

    assert_response :unprocessable_content
    assert_match(/10 points valides/, JSON.parse(response.body)["error"])
  end

  test "noisy fixes are dropped, and the answer says how many" do
    points = walk(40)
    5.times { |i| points[i + 3][:accuracy] = 65.0 }

    deposit(points)

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal 35, body["points"]
    assert_equal 5, body["dropped"]
  end

  test "a plan without a geographic anchor refuses the deposit" do
    @scene.recordable.update!(geo: {})

    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      deposit(walk(40))
    end
    assert_response :unprocessable_content
  end

  test "a session reader cannot record a survey" do
    patch conception_role_path, params: { role: "reader", design_id: @design.id }

    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      deposit(walk(40))
    end
    assert_response :forbidden
  end

  test "a concept of another hub is invisible, not merely refused" do
    other_hub = hubs(:catalunya)
    other = Project.create!(hub: other_hub, name: "Ailleurs", kind: "design",
                            creator: users(:two), access: "all_access")
    foreign = Recording.compose!(bucket: other, creator: users(:two), title: "Concept",
                                 recordable: Concept.new(width_m: WIDTH_M, height_m: HEIGHT_M,
                                                         geo: { "anchor" => { "x" => @anchor_x, "y" => @anchor_y },
                                                                "grid" => [ [ 1.0 ] ] }))

    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      deposit(walk(40), concept_id: foreign.id)
    end
    assert_response :not_found, "un concept d'un autre hub n'existe pas — il ne se refuse pas"
  end

  # LE PLAN ÉMET CE QU'IL FAUT POUR ARPENTER — et rien qui ressemble à la math
  # Lambert : seulement six nombres, calculés au serveur.
  test "the plan serves the affine coefficients and the survey button" do
    get project_conception_editor_path(@design)

    assert_response :success
    assert_select "[data-testid=survey-panel]"
    assert_select "[data-testid=survey-start]"
    assert_select "[data-testid=survey-live]"
    affine = JSON.parse(css_select("[data-surveying-affine-value]").first["data-surveying-affine-value"])
    assert_in_delta LAT, affine["lat"], 1e-5
    assert_in_delta LON, affine["lon"], 1e-5
    assert_operator affine["x_per_lon"], :>, 0
    assert_operator affine["y_per_lat"], :<, 0
  end

  test "an unanchored plan explains itself instead of offering a mute button" do
    @scene.recordable.update!(geo: {})

    get project_conception_editor_path(@design)

    assert_response :success
    assert_select "[data-testid=survey-not-anchored]"
    assert_select "[data-testid=survey-start]", false
  end
end
