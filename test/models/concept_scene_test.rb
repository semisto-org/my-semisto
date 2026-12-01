require "test_helper"

# 7b.4-V1 (ISC-495/496/497 socle) — la scène Concept et ses objets : géométrie
# normalisée 0..1, conversion en m² UNIQUEMENT via la calibration de la scène,
# quantités maîtres (D5) d'où la densité se déduit.
class ConceptSceneTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "Jardin-forêt test", kind: "design", creator: @user)
    @concept = Recording.compose!(bucket: @project, creator: @user,
                                  recordable: Concept.new, title: "Plan").recordable
  end

  def compose_patch(vertices:, **attrs)
    Recording.compose!(bucket: @project, creator: @user, parent: @concept.recording,
                       recordable: Patch.new({ name: "Verger", vertices: vertices }.merge(attrs)),
                       title: "Verger").recordable
  end

  test "a scene without extent is not calibrated and yields no area" do
    assert_not @concept.calibrated?
    assert_nil @concept.area_m2_of(0.5)
  end

  test "a patch needs at least 3 in-bounds vertices" do
    assert_not Patch.new(name: "X", vertices: [ [ 0, 0 ], [ 1, 1 ] ]).valid?
    assert_not Patch.new(name: "X", vertices: [ [ 0, 0 ], [ 2, 0 ], [ 1, 1 ] ]).valid?
    assert Patch.new(name: "X", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]).valid?
  end

  test "normalized area follows the shoelace formula" do
    # Le quart bas-gauche de la scène : 0,5 × 0,5 = 0,25.
    patch = compose_patch(vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ], [ 0, 0.5 ] ])
    assert_in_delta 0.25, patch.normalized_area, 0.0001
  end

  test "area_m2 is nil until the scene is calibrated, then converts through it" do
    patch = compose_patch(vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ], [ 0, 0.5 ] ])
    assert_nil patch.area_m2

    @concept.update!(width_m: 40, height_m: 20) # scène de 800 m²
    assert_equal 200.0, patch.reload.area_m2
  end

  test "quantities are the master input, density derives from them (D5)" do
    @concept.update!(width_m: 40, height_m: 20)
    patch = compose_patch(vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ], [ 0, 0.5 ] ]) # 200 m²
    item = Recording.compose!(bucket: @project, creator: @user,
                              recordable: PaletteItem.new(strata: "shrub", name: "Cassissier"),
                              title: "Cassissier").recordable
    line = Recording.compose!(bucket: @project, creator: @user, parent: patch.recording,
                              recordable: PatchItem.new(palette_item: item, quantity: 100),
                              title: "Cassissier").recordable

    assert_equal 100, patch.quantity_total
    assert_in_delta 0.5, line.density, 0.001
    assert_in_delta 0.5, patch.density, 0.001
  end

  test "the strata density referential exposes ranges and geometric defaults" do
    assert_equal 0.3..3.0, StrataDensity.range_for("herbaceous")
    assert_nil StrataDensity.range_for("aquatic")
    assert_in_delta 0.95, StrataDensity.default_for("herbaceous"), 0.001 # √(0,3 × 3)
    assert_in_delta 6.0, StrataDensity.default_for("ground_cover"), 0.001 # √(3 × 12)
    assert_equal 1.0, StrataDensity.default_for("aquatic")
  end

  test "the drop prefills quantity from target density × area, one plant floor (ISC-497)" do
    @concept.update!(width_m: 40, height_m: 20)
    patch = compose_patch(vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ], [ 0, 0.5 ] ]) # 200 m²

    targeted = PaletteItem.new(strata: "shrub", name: "Cassissier", target_density: 0.5)
    assert_equal 100, targeted.default_quantity_for(patch)

    fallback = PaletteItem.new(strata: "herbaceous", name: "Consoude")
    assert_equal 190, fallback.default_quantity_for(patch) # défaut de strate 0,95/m²

    sparse = PaletteItem.new(strata: "canopy", name: "Noyer", target_density: 0.001)
    assert_equal 1, sparse.default_quantity_for(patch) # jamais zéro plant

    uncalibrated = compose_patch(vertices: [ [ 0.6, 0.6 ], [ 0.9, 0.6 ], [ 0.9, 0.9 ] ])
    @concept.update!(width_m: nil, height_m: nil)
    assert_equal 1, targeted.default_quantity_for(uncalibrated.reload)
  end

  test "a palette item guards its status and target density" do
    assert PaletteItem.new(name: "X", strata: "shrub").proposed?
    assert_not PaletteItem.new(name: "X", strata: "shrub", status: "n'importe").valid?
    assert_not PaletteItem.new(name: "X", strata: "shrub", target_density: -1).valid?
    assert PaletteItem.new(name: "X", strata: "shrub", status: "discarded", target_density: 0.5).valid?
  end

  test "calibration derives the scene extent from a known segment (ISC-496)" do
    # Segment horizontal d'un demi-monde : 800 px monde ; 20 m réels ⇒ 40 px/m
    # ⇒ scène de 40 m × 22,5 m (le monde 1600×900 est isotrope).
    @concept.calibrate!(ax: 0.25, ay: 0.5, bx: 0.75, by: 0.5, distance_m: 20)
    assert_equal 40.0, @concept.width_m.to_f
    assert_equal 22.5, @concept.height_m.to_f
    assert_equal 40.0, @concept.px_per_m
    assert @concept.calibrated?

    assert_raises(ActiveRecord::RecordInvalid) { @concept.calibrate!(ax: 0.5, ay: 0.5, bx: 0.5, by: 0.5, distance_m: 10) }
    assert_raises(ActiveRecord::RecordInvalid) { @concept.calibrate!(ax: 0, ay: 0, bx: 1, by: 0, distance_m: 0) }
  end

  test "a patch knows whether a point is inside (ray casting)" do
    patch = compose_patch(vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ])
    assert patch.contains?(0.4, 0.4)
    assert_not patch.contains?(0.1, 0.1)
    assert_not patch.contains?(0.7, 0.4)
  end

  test "seeding markers places them inside the polygon as spine children of the patch (ISC-499)" do
    patch = compose_patch(vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ])
    item = Recording.compose!(bucket: @project, creator: @user,
                              recordable: PaletteItem.new(strata: "shrub", name: "Cassissier"),
                              title: "Cassissier").recordable

    placed = patch.seed_markers!(palette_item: item, count: 12, creator: @user)
    assert_equal 12, placed
    markers = patch.marker_recordings.preload(:recordable).to_a
    assert_equal 12, markers.size
    markers.each do |m|
      assert_equal patch.recording.id, m.parent_id, "un marqueur placé est un enfant spine du patch"
      assert patch.contains?(m.recordable.x.to_f, m.recordable.y.to_f), "semé DANS le polygone"
      assert_equal item.id, m.recordable.palette_item_id
    end
    assert_equal (1..12).to_a, markers.map { |m| m.recordable.number }.sort

    # Une seconde vague continue la numérotation, sans collision.
    patch.seed_markers!(palette_item: item, count: 3, creator: @user)
    assert_equal 15, patch.marker_recordings.count
    assert_equal (1..15).to_a, patch.marker_recordings.preload(:recordable).map { |m| m.recordable.number }.sort
  end

  test "canvas features enforce their geometry by kind" do
    assert CanvasFeature.new(kind: "water", geometry: { "points" => [ [ 0.1, 0.1 ], [ 0.2, 0.1 ], [ 0.2, 0.2 ] ] }).valid?
    assert_not CanvasFeature.new(kind: "water", geometry: { "points" => [ [ 0.1, 0.1 ], [ 0.2, 0.1 ] ] }).valid?
    assert CanvasFeature.new(kind: "access", geometry: { "points" => [ [ 0, 0.5 ], [ 1, 0.5 ] ] }).valid?
    assert CanvasFeature.new(kind: "structure", geometry: { "points" => [ [ 0.3, 0.3 ] ] }).valid?
    assert_not CanvasFeature.new(kind: "structure", geometry: { "points" => [ [ 0.3, 0.3 ], [ 0.4, 0.4 ] ] }).valid?
    assert_not CanvasFeature.new(kind: "animal", geometry: { "points" => [ [ 1.2, 0.3 ] ] }).valid?
    assert_not CanvasFeature.new(kind: "fence", geometry: { "points" => [ [ 0.1, 0.1 ] ] }).valid?
  end
end
