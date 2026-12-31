require "test_helper"
require Rails.root.join("db/migrate/20260920020001_migrate_concept_background_to_list")

# #1325 (ISC-1372) — LE FOND UNIQUE DEVIENT LE PREMIER DE SA LISTE, sans perdre
# un octet.
#
# Le point qui compte : l'image n'est PAS recopiée. La ligne
# `active_storage_attachments` change de receveur, si bien que le blob, ses
# métadonnées analysées et ses variantes déjà calculées survivent — une ortho de
# 72 Mo ne se re-télécharge ni ne se re-convertit. Et le retour est EXACT : les
# colonnes `background_rotation`, `background_tiles` et `geo->'drone'` ne sont
# pas effacées par la passe, ce qui rend le `down` fidèle sans reconstruction.
#
# La passe s'appelle seule (`migrate!` / `rollback!`), donc elle se teste sur une
# scène fabriquée ICI — exactement le patron de #1284.
class ConceptBackgroundMigrationTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt hérité", kind: "design",
                              creator: @user, access: "all_access")
    @recording = Recording.compose!(bucket: @design, creator: @user,
                                    recordable: Concept.new(width_m: 150, height_m: 84), title: "Concept")
    @concept = @recording.recordable
  end

  # Une scène TELLE QU'ELLE ÉTAIT avant #1325 : un attachement `background` sur
  # le concept, sa pyramide `background_pyramid`, sa rotation et son jsonb de
  # tuiles. On les pose en SQL/ActiveStorage bruts — les associations du modèle
  # n'existent plus, c'est tout le sujet de la migration.
  def inherited_scene!(rotation: 242.4, tiles: nil, avec_pyramide: true)
    image = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("ortho"), filename: "ortho.jpg", content_type: "image/jpeg"
    )
    image.update!(metadata: image.metadata.merge("width" => 4096, "height" => 2048, "analyzed" => true))
    ActiveStorage::Attachment.create!(name: "background", record: @concept, blob: image)

    pyramide = nil
    if avec_pyramide
      pyramide = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("tiff"), filename: "ortho-pyramid.tif", content_type: "image/tiff"
      )
      ActiveStorage::Attachment.create!(name: "background_pyramid", record: @concept, blob: pyramide)
    end

    tiles ||= { "state" => "ready", "source_blob_id" => image.id, "pyramid_blob_id" => pyramide&.id,
                "width" => 4096, "height" => 2048, "tile_size" => 256, "levels" => 5 }
    @concept.update_columns(background_rotation: rotation, background_tiles: tiles,
                            geo: { "drone" => { "north_rotation" => 117.6, "scene_width_m" => 142.22 } })
    [ image, pyramide, tiles ]
  end

  def migrate! = MigrateConceptBackgroundToList.migrate!
  def rollback! = MigrateConceptBackgroundToList.rollback!

  test "une scène avec fond reçoit un ConceptBackground qui porte le MÊME blob" do
    image, pyramide, tiles = inherited_scene!

    migrate!
    @concept.reload

    assert_equal 1, @concept.backgrounds.count
    background = @concept.backgrounds.first
    assert_equal "Fond de plan", background.name
    assert_equal background.id, @concept.default_background_id, "le fond hérité devient le défaut de la scène"

    assert background.image.attached?
    assert_equal image.id, background.image.blob.id, "le MÊME blob : aucune copie de fichier"
    assert_equal 4096, background.image.blob.metadata["width"], "les métadonnées analysées survivent"
    assert background.pyramid.attached?
    assert_equal pyramide.id, background.pyramid.blob.id

    assert_equal 242.4, background.rotation.to_f
    assert_equal tiles, background.tiles
    assert_equal({ "north_rotation" => 117.6, "scene_width_m" => 142.22 }, background.drone)
    assert background.tiled?, "une pyramide prête reste prête après la migration"
    assert background.neutral_pose?, "le fond hérité garde EXACTEMENT le cadrage qu'il avait"
  end

  test "l'attachement CHANGE de receveur au lieu d'être dupliqué" do
    image, = inherited_scene!

    assert_no_difference -> { ActiveStorage::Blob.count } do
      assert_no_difference -> { ActiveStorage::Attachment.where(blob_id: image.id).count } do
        migrate!
      end
    end

    attachment = ActiveStorage::Attachment.find_by(blob_id: image.id)
    assert_equal "ConceptBackground", attachment.record_type
    assert_equal "image", attachment.name
  end

  test "une scène SANS fond ne reçoit rien — on ne fabrique pas de fond vide" do
    migrate!
    assert_equal 0, @concept.reload.backgrounds.count
    assert_nil @concept.default_background_id
  end

  test "un fond sans pyramide migre aussi, et sans pyramide" do
    inherited_scene!(avec_pyramide: false, tiles: {})

    migrate!
    background = @concept.reload.backgrounds.first
    assert background.image.attached?
    assert_not background.pyramid.attached?
    assert_equal({}, background.tiles)
  end

  test "la passe est idempotente : la rejouer ne double aucun fond" do
    inherited_scene!

    migrate!
    assert_no_difference -> { ConceptBackground.count } do
      migrate!
    end
  end

  test "le retour rend l'attachement à la scène et vide la liste" do
    image, pyramide, = inherited_scene!
    migrate!

    rollback!
    @concept.reload

    assert_equal 0, @concept.backgrounds.count
    assert_nil @concept.default_background_id

    render = ActiveStorage::Attachment.find_by(blob_id: image.id)
    assert_equal "Concept", render.record_type
    assert_equal @concept.id, render.record_id
    assert_equal "background", render.name

    pyramide_render = ActiveStorage::Attachment.find_by(blob_id: pyramide.id)
    assert_equal "Concept", pyramide_render.record_type
    assert_equal "background_pyramid", pyramide_render.name

    # Les colonnes d'avant n'ont jamais été touchées : le retour est exact sans
    # rien avoir à reconstruire.
    assert_equal 242.4, @concept.background_rotation.to_f
    assert_equal "ready", @concept.background_tiles["state"]
    assert_equal 117.6, @concept.geo.dig("drone", "north_rotation")
  end
end
