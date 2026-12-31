require "test_helper"

# 7b.4-V1 T7c (ISC-504, D9) — le snapshot fige patches, compositions,
# marqueurs, palette, calques et calibration ; la restauration reconstruit le
# canvas et remet la palette à l'état figé SANS perdre les specimens ajoutés
# depuis (additive). Round-trip fidèle.
class DesignVersionTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @design = Project.create!(hub: hubs(:wallonie), name: "Design versions", kind: "design", creator: @user)
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    @cassis = Recording.compose!(bucket: @design, creator: @user,
                                 recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub"),
                                 title: "Cassissier").recordable
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                recordable: Patch.new(name: "Verger", state: "validated", color: "#1f6b46",
                                                      vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ], [ 0, 1 ] ]),
                                title: "Verger")
    Recording.compose!(bucket: @design, creator: @user, parent: @patch,
                       recordable: PatchItem.new(palette_item: @cassis, quantity: 45), title: nil)
    @patch.recordable.seed_markers!(palette_item: @cassis, count: 3, creator: @user)
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: CanvasFeature.new(kind: "water", name: "", geometry: { "points" => [ [ 0.1, 0.1 ], [ 0.2, 0.1 ], [ 0.2, 0.2 ] ] }),
                       title: nil)
  end

  test "capture freezes the canvas, the palette and the metrics" do
    data = DesignVersion.capture(@scene)
    assert_equal({ "patches" => 1, "area_m2" => 100.0, "plants" => 45 }, data[:metrics])
    assert_equal 1, data[:snapshot]["patches"].size
    assert_equal 3, data[:snapshot]["patches"][0]["markers"].size
    assert_equal 1, data[:snapshot]["features"].size
    assert_equal [ @cassis.id ], data[:snapshot]["palette"].map { |d| d["ref"] }
    assert_equal 10.0, data[:snapshot].dig("concept", "width_m")
  end

  test "restore is a faithful round-trip — and additive on the palette" do
    data = DesignVersion.capture(@scene)
    version = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                 recordable: DesignVersion.new(kind: "named", snapshot: data[:snapshot], metrics: data[:metrics]),
                                 title: "V1").recordable

    # Mutations POST-version : renommage, quantité, suppression du calque
    # d'eau, specimen ajouté, palette modifiée, décalibration.
    @patch.recordable.update!(name: "Saccagé", state: "sketch")
    line = @patch.children.active.where(recordable_type: "PatchItem").first
    line.recordable.update!(quantity: 900)
    @scene.children.active.where(recordable_type: "CanvasFeature").first.trash!
    @cassis.update!(common_name: "Renommé", supplier: "X")
    addition = Recording.compose!(bucket: @design, creator: @user,
                               recordable: PaletteItem.new(name: "Symphytum officinale", strata: "herbaceous"),
                               title: "Consoude").recordable
    @scene.recordable.update!(width_m: nil, height_m: nil)

    version.restore_into!(@scene, actor: @user)

    # Le canvas est revenu à l'état figé.
    patches = @scene.children.active.where(recordable_type: "Patch").preload(:recordable)
    assert_equal 1, patches.size
    restored = patches.first.recordable
    assert_equal [ "Verger", "validated" ], [ restored.name, restored.state ]
    lines = patches.first.children.active.where(recordable_type: "PatchItem").preload(:recordable)
    assert_equal [ 45 ], lines.map { |r| r.recordable.quantity }
    assert_equal @cassis.id, lines.first.recordable.palette_item_id, "la composition re-pointe l'item VIVANT"
    assert_equal 3, patches.first.children.active.where(recordable_type: "PlantMarker").count
    assert_equal 1, @scene.children.active.where(recordable_type: "CanvasFeature").count
    assert_equal 10.0, @scene.recordable.reload.width_m.to_f

    # La palette : l'état figé revient, l'ajout POSTÉRIEUR reste (rien n'est perdu).
    assert_equal "Cassissier", @cassis.reload.common_name
    assert_nil @cassis.supplier
    assert addition.reload.persisted?
    assert_equal "active", addition.recording.reload.status
  end

  test "a deleted palette item is recreated by restore and remapped" do
    data = DesignVersion.capture(@scene)
    version = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                 recordable: DesignVersion.new(kind: "named", snapshot: data[:snapshot], metrics: data[:metrics]),
                                 title: "V1").recordable

    @cassis.recording.trash!
    version.restore_into!(@scene, actor: @user)

    revived = PaletteItem.joins(:recording).where(recordings: { bucket_id: @design.id, status: "active" })
                         .find_by(name: "Ribes nigrum")
    assert revived, "le specimen supprimé renaît du snapshot"
    line = @scene.children.active.where(recordable_type: "Patch").first
                 .children.active.where(recordable_type: "PatchItem").first
    assert_equal revived.id, line.recordable.palette_item_id, "la composition re-pointe le specimen recréé"
  end
end
