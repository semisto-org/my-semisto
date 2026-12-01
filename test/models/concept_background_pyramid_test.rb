require "test_helper"
require "vips"

# #709 — la pyramide de tuiles : quand elle se fabrique, ce qu'elle écrit, et
# surtout que la tuile servie est la BONNE RÉGION au BON NIVEAU. Un code 200 ne
# prouve rien ici : un crop décalé d'une tuile, ou une page de pyramide prise
# pour une autre, répond 200 tout aussi bien.
class ConceptBackgroundPyramidTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  # Les quadrants : rouge / vert en haut, bleu / jaune en bas. Une couleur
  # moyenne suffit alors à dire QUEL morceau de l'image on a reçu.
  QUADRANTS = { top_left: [ 255, 0, 0 ], top_right: [ 0, 255, 0 ],
                bottom_left: [ 0, 0, 255 ], bottom_right: [ 255, 255, 0 ] }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt tuilé", kind: "design",
                              creator: @user, access: "all_access")
    @recording = Recording.compose!(bucket: @design, creator: @user,
                                    recordable: Concept.new(width_m: 150, height_m: 84), title: "Concept")
    # #1325 — la pyramide appartient au FOND, plus à la scène : une scène en
    # porte désormais plusieurs, chacun la sienne. Le banc change de receveur,
    # pas d'exigence.
    @background = @recording.recordable.backgrounds.create!(name: "Ortho")
  end

  def concept = @recording.recordable.reload

  def background = @background.reload

  # L'image de fixture est construite EN RUBY avec ruby-vips, jamais par un
  # appel à `magick` : ImageMagick n'est pas installé en production, et une
  # fixture qui en dépend force des `skip` au lieu de tester.
  def quadrant_jpeg(width: 2048, height: 1024)
    half = ->(rgb) { Vips::Image.black(width / 2, height / 2).new_from_image(rgb).copy(interpretation: :srgb) }
    top = half.call(QUADRANTS[:top_left]).join(half.call(QUADRANTS[:top_right]), :horizontal)
    bottom = half.call(QUADRANTS[:bottom_left]).join(half.call(QUADRANTS[:bottom_right]), :horizontal)
    top.join(bottom, :vertical).cast(:uchar).jpegsave_buffer(Q: 95)
  end

  def attach_background!(width: 2048, height: 1024)
    background.image.attach(io: StringIO.new(quadrant_jpeg(width: width, height: height)),
                            filename: "ortho.jpg", content_type: "image/jpeg")
    background.image.blob.analyze
  end

  # Fabriquer une vraie ortho de 8193 px coûterait des secondes par test — on
  # descend le seuil, exactement comme le banc d'orientation stube
  # `WalOnMapClient.fetch_grid`. Restauration garantie en `ensure`.
  def with_tile_threshold(value, &block)
    stub_singleton(ConceptBackground, :tile_threshold, -> { value }, &block)
  end

  def average_rgb(webp_bytes)
    image = Vips::Image.new_from_buffer(webp_bytes, "")
    (0...3).map { |band| image.extract_band(band).avg.round }
  end

  # Le JPEG et le webp arrondissent : on compare à la tolérance, pas à l'octet.
  def assert_quadrant(expected, bytes, message)
    actual = average_rgb(bytes)
    QUADRANTS[expected].each_with_index do |value, index|
      assert_in_delta value, actual[index], 24, "#{message} — attendu #{QUADRANTS[expected].inspect}, reçu #{actual.inspect}"
    end
  end

  # ── Le seuil ────────────────────────────────────────────────────────────
  test "un fond sous le seuil ne déclenche aucune pyramide" do
    with_tile_threshold(4096) do
      attach_background!
      assert_no_enqueued_jobs(only: BackgroundPyramidJob) { background.prepare! }
      assert_equal({}, background.tiles)
      assert_not background.tiling_worthwhile?
      assert_not background.tiled?
    end
  end

  test "un fond au-dessus du seuil enfile le job et se déclare en attente" do
    with_tile_threshold(1024) do
      attach_background!
      assert_enqueued_with(job: BackgroundPyramidJob) { background.prepare! }

      assert background.tiling_worthwhile?
      assert_equal "pending", background.tiles["state"]
      assert_equal background.image.blob.id, background.tiles["source_blob_id"]
      assert background.tiles["enqueued_at"].present?
      # En attente n'est PAS tuilé : l'éditeur doit se comporter comme avant.
      assert_not background.tiled?
    end
  end

  # ── La génération ───────────────────────────────────────────────────────
  test "le job écrit une géométrie relue du fichier produit" do
    with_tile_threshold(1024) do
      attach_background!
      perform_enqueued_jobs { background.prepare! }

      tiles = background.tiles
      assert_equal "ready", tiles["state"]
      assert background.tiled?
      assert background.pyramid.attached?
      assert_equal 2048, tiles["width"]
      assert_equal 1024, tiles["height"]
      assert_equal 256, tiles["tile_size"]
      assert_equal background.pyramid.blob.id, tiles["pyramid_blob_id"]
      assert tiles["generated_at"].present?

      # Les niveaux annoncés sont ceux du TIFF, pas une estimation.
      BackgroundPyramid.with_local_path(background.pyramid.blob) do |path|
        assert_equal Vips::Image.new_from_file(path).get("n-pages").to_i, tiles["levels"]
      end
    end
  end

  test "remplacer le fond pendant la génération n'écrit pas un état périmé" do
    with_tile_threshold(1024) do
      attach_background!
      stale_id = background.image.blob.id
      background.prepare!
      clear_enqueued_jobs

      # Le fond est remplacé PENDANT la génération — le cas réel : une ortho de
      # 72 Mo se tuile en minutes, largement de quoi téléverser autre chose.
      original = BackgroundPyramid.method(:with_local_path)
      swap_midway = lambda do |blob, &block|
        attach_background!
        original.call(blob, &block)
      end
      stub_singleton(BackgroundPyramid, :with_local_path, swap_midway) do
        BackgroundPyramidJob.perform_now(background.id)
      end

      assert_not_equal stale_id, background.image.blob.id
      # Le job du blob d'AVANT s'efface : il ne réécrit rien, sinon il servirait
      # les tuiles de l'image précédente pour la nouvelle.
      assert_not_equal "ready", background.tiles["state"]
      assert_not background.tiled?
    end
  end

  test "la garde anti-obsolescence refuse de servir la pyramide d'une autre image" do
    with_tile_threshold(1024) do
      attach_background!
      perform_enqueued_jobs { background.prepare! }
      assert background.tiled?

      # Un chemin d'attachement exotique qui sauterait `prepare_background!` :
      # la pyramide est toujours là, mais elle décrit l'image précédente.
      background.image.attach(io: StringIO.new(quadrant_jpeg), filename: "autre.jpg", content_type: "image/jpeg")
      assert_not background.tiled?,
                 "une pyramide dont le source_blob_id ne colle plus ne doit jamais être servie"
    end
  end

  test "un échec de génération finit en failed plutôt qu'en attente éternelle" do
    with_tile_threshold(1024) do
      attach_background!
      background.prepare!

      exploding = ->(*) { raise Vips::Error, "décodage impossible" }

      # Première tentative : une erreur transitoire se retente, l'état reste en
      # attente — on ne condamne pas un fond pour un disque momentanément lent.
      stub_singleton(BackgroundPyramid, :with_local_path, exploding) do
        assert_enqueued_with(job: BackgroundPyramidJob) { BackgroundPyramidJob.perform_now(background.id) }
      end
      assert_equal "pending", background.tiles["state"]

      # Dernière tentative : là, on l'écrit. Un `failed` fait retomber l'éditeur
      # sur le comportement d'avant les tuiles, au lieu d'une attente éternelle.
      # ActiveJob compte les tentatives PAR clause `retry_on` (`exception_executions`,
      # clé = la liste d'exceptions) : on se place à la dernière.
      last_try = BackgroundPyramidJob.new(background.id)
      last_try.exception_executions = { "[StandardError]" => 2 }
      stub_singleton(BackgroundPyramid, :with_local_path, exploding) { last_try.perform_now }

      assert_equal "failed", background.tiles["state"]
      assert_equal "Vips::Error", background.tiles["error"]
      assert_not background.tiled?
    end
  end

  test "la rotation et le calage ne touchent pas l'état des tuiles" do
    with_tile_threshold(1024) do
      attach_background!
      perform_enqueued_jobs { background.prepare! }
      before = background.tiles

      background.rotate!(degrees: 117.6)
      concept.calibrate_from_width!(150)
      concept.rescale_by!(5)
      concept.anchor_and_cache_geo!(lambert_x: 190_000, lambert_y: 120_000) rescue nil
      concept.nudge_anchor!(dx_m: 2, dy_m: -3) rescue nil

      assert_equal before, background.tiles
      assert background.tiled?, "tourner le fond est un transform client : les tuiles ne bougent pas"
    end
  end

  # ── LE CŒUR : la tuile servie est la bonne région, au bon niveau ────────
  test "chaque coin du niveau 0 rend son quadrant" do
    with_tile_threshold(1024) do
      attach_background!
      perform_enqueued_jobs { background.prepare! }

      blob = background.pyramid.blob
      # 2048×1024 en tuiles de 256 : 8 colonnes, 4 rangées.
      assert_quadrant :top_left, BackgroundPyramid.tile(blob, level: 0, tx: 0, ty: 0), "coin haut-gauche"
      assert_quadrant :top_right, BackgroundPyramid.tile(blob, level: 0, tx: 7, ty: 0), "coin haut-droit"
      assert_quadrant :bottom_left, BackgroundPyramid.tile(blob, level: 0, tx: 0, ty: 3), "coin bas-gauche"
      assert_quadrant :bottom_right, BackgroundPyramid.tile(blob, level: 0, tx: 7, ty: 3), "coin bas-droit"
    end
  end

  test "le dernier niveau tient dans une tuile et montre encore les quatre quadrants" do
    with_tile_threshold(1024) do
      attach_background!
      perform_enqueued_jobs { background.prepare! }

      blob = background.pyramid.blob
      last = background.tiles["levels"].to_i - 1
      bytes = BackgroundPyramid.tile(blob, level: last, tx: 0, ty: 0)
      assert bytes.present?, "le dernier niveau doit tenir dans la tuile (0,0)"

      image = Vips::Image.new_from_buffer(bytes, "")
      # La vue d'ensemble : chaque quart de la tuile porte son quadrant. C'est
      # ce qui prouve que `page: level` désigne bien une RÉDUCTION de la même
      # image, et non une autre région.
      w = image.width / 2
      h = image.height / 2
      { top_left: [ 0, 0 ], top_right: [ w, 0 ], bottom_left: [ 0, h ], bottom_right: [ w, h ] }.each do |name, (x, y)|
        crop = image.crop(x, y, w, h)
        actual = (0...3).map { |band| crop.extract_band(band).avg.round }
        QUADRANTS[name].each_with_index do |value, index|
          assert_in_delta value, actual[index], 24, "#{name} au niveau #{last} — reçu #{actual.inspect}"
        end
      end
    end
  end

  test "une tuile hors bornes rend nil au lieu de lever" do
    with_tile_threshold(1024) do
      attach_background!
      perform_enqueued_jobs { background.prepare! }

      blob = background.pyramid.blob
      levels = background.tiles["levels"].to_i
      assert_nil BackgroundPyramid.tile(blob, level: levels, tx: 0, ty: 0), "niveau au-delà de n-pages"
      assert_nil BackgroundPyramid.tile(blob, level: 0, tx: 999, ty: 0), "colonne au-delà de la largeur"
      assert_nil BackgroundPyramid.tile(blob, level: 0, tx: 0, ty: 999), "rangée au-delà de la hauteur"
    end
  end

  # ── L'état « la file n'a pas tourné » ───────────────────────────────────
  test "une attente trop vieille est signalée comme en panne" do
    with_tile_threshold(1024) do
      attach_background!
      background.prepare!
      assert background.tiles_pending?
      assert_not background.tiles_stalled?, "une attente fraîche n'est pas une panne"

      background.update!(tiles: background.tiles.merge(
        "enqueued_at" => 11.minutes.ago.iso8601
      ))
      assert background.tiles_stalled?
    end
  end

  test "remplacer le fond purge la pyramide et repart en attente" do
    with_tile_threshold(1024) do
      attach_background!
      perform_enqueued_jobs { background.prepare! }
      assert background.tiled?

      attach_background!
      assert_enqueued_with(job: BackgroundPyramidJob) { background.prepare! }
      assert_equal "pending", background.tiles["state"]
      assert_not background.tiled?
    end
  end

  # ── Le backfill ─────────────────────────────────────────────────────────
  test "le backfill enfile les éligibles et ne rejoue pas une seconde fois" do
    with_tile_threshold(1024) do
      attach_background!
      background.image.blob.analyze
      background.update!(tiles: {}) # comme un fond déposé avant #709

      Rails.application.load_tasks unless Rake::Task.task_defined?("concepts:backfill_pyramids")
      task = Rake::Task["concepts:backfill_pyramids"]

      assert_enqueued_jobs 1, only: BackgroundPyramidJob do
        capture_io { task.invoke }
      end
      assert_equal "pending", background.tiles["state"]

      # Idempotence : la deuxième exécution voit une attente fraîche et passe.
      task.reenable
      assert_no_enqueued_jobs(only: BackgroundPyramidJob) { capture_io { task.invoke } }
    end
  end
end
