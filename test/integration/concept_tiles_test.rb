require "test_helper"
require "vips"

# #709 — l'endpoint de tuiles et ce que la vue en fait. Deux exigences qui ne se
# négocient pas : l'isolation par hub (une ortho de 15 ha ne fuit pas plus que
# le concept qui la porte), et JAMAIS de 500 — une tuile manquante est un 404,
# et l'éditeur continue de tourner sur le fond allégé posé dessous.
class ConceptTilesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt tuilé", kind: "design",
                              creator: @user, access: "all_access")
    @recording = Recording.compose!(bucket: @design, creator: @user,
                                    recordable: Concept.new(width_m: 150, height_m: 84), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @recording, position: 99)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def concept = @recording.recordable.reload

  # #1325 — la pyramide appartient au FOND, plus à la scène. Le banc change de
  # receveur, pas d'exigence : isolation par hub, et jamais de 500.
  def background = (@background ||= @recording.recordable.backgrounds.create!(name: "Ortho")).reload

  def ortho_jpeg(width: 4096, height: 2048)
    half = ->(rgb) { Vips::Image.black(width / 2, height / 2).new_from_image(rgb).copy(interpretation: :srgb) }
    top = half.call([ 255, 0, 0 ]).join(half.call([ 0, 255, 0 ]), :horizontal)
    bottom = half.call([ 0, 0, 255 ]).join(half.call([ 255, 255, 0 ]), :horizontal)
    top.join(bottom, :vertical).cast(:uchar).jpegsave_buffer(Q: 95)
  end

  def attach_background!
    background.image.attach(io: StringIO.new(ortho_jpeg), filename: "ortho.jpg", content_type: "image/jpeg")
    background.image.blob.analyze
    concept.update!(default_background: background) if concept.default_background_id.nil?
  end

  def with_tile_threshold(value, &block)
    stub_singleton(ConceptBackground, :tile_threshold, -> { value }, &block)
  end

  def tiled!
    attach_background!
    perform_enqueued_jobs { background.prepare! }
    assert background.tiled?
  end

  # ── La tuile servie ─────────────────────────────────────────────────────
  test "une tuile arrive en webp, avec le cache d'un contenu immuable" do
    with_tile_threshold(1024) do
      tiled!
      get concept_tile_path(@recording, 0, 0, 0)

      assert_response :success
      assert_equal "image/webp", response.media_type
      # Rails réordonne les directives : on vérifie chacune, pas la chaîne.
      cache = response.headers["Cache-Control"]
      ConceptTilesController::CACHE_CONTROL.split(", ").each { |directive| assert_includes cache, directive }
      assert response.body.bytesize.positive?
      # C'est bien une image décodable, pas un corps vide qui répondrait 200.
      assert_equal 256, Vips::Image.new_from_buffer(response.body, "").width
    end
  end

  test "la tuile servie est la bonne région — le coin bas-droit est jaune" do
    with_tile_threshold(1024) do
      tiled!
      get concept_tile_path(@recording, 0, 15, 7)
      assert_response :success

      image = Vips::Image.new_from_buffer(response.body, "")
      rgb = (0...3).map { |band| image.extract_band(band).avg.round }
      assert_in_delta 255, rgb[0], 24
      assert_in_delta 255, rgb[1], 24
      assert_in_delta 0, rgb[2], 24
    end
  end

  # ── Les 404 : tous les chemins, jamais un 500 ───────────────────────────
  test "un concept non tuilé rend 404" do
    attach_background! # petit fond, aucune pyramide
    background.prepare!
    assert_not background.tiled?

    get concept_tile_path(@recording, 0, 0, 0)
    assert_response :not_found
  end

  test "une pyramide encore en préparation rend 404" do
    with_tile_threshold(1024) do
      attach_background!
      background.prepare! # enfilé, jamais exécuté
      assert_equal "pending", background.tiles["state"]

      get concept_tile_path(@recording, 0, 0, 0)
      assert_response :not_found
    end
  end

  test "une pyramide en échec rend 404" do
    with_tile_threshold(1024) do
      tiled!
      background.update!(tiles: background.tiles.merge("state" => "failed"))

      get concept_tile_path(@recording, 0, 0, 0)
      assert_response :not_found
    end
  end

  test "une pyramide qui ne correspond plus au fond rend 404" do
    with_tile_threshold(1024) do
      tiled!
      # Le fond change sans repasser par `prepare_background!` : la pyramide
      # décrit l'image d'avant. On préfère ne rien servir.
      background.image.attach(io: StringIO.new(ortho_jpeg), filename: "autre.jpg", content_type: "image/jpeg")

      get concept_tile_path(@recording, 0, 0, 0)
      assert_response :not_found
    end
  end

  test "des indices hors bornes rendent 404 sans lever" do
    with_tile_threshold(1024) do
      tiled!
      get concept_tile_path(@recording, 0, 99, 0)
      assert_response :not_found
      get concept_tile_path(@recording, 0, 0, 99)
      assert_response :not_found
      get concept_tile_path(@recording, 42, 0, 0)
      assert_response :not_found
    end
  end

  test "des indices non numériques rendent 404 plutôt que la tuile 0,0,0" do
    with_tile_threshold(1024) do
      tiled!
      # `"x".to_i` vaut 0 : sans garde explicite, une URL absurde servirait la
      # première tuile et masquerait un bug d'appelant.
      get "/concepts/#{@recording.id}/tiles/x/x/x"
      assert_response :not_found
    end
  end

  # La contrainte de route a été retirée pour que le lint des surfaces
  # publiques (ISC-41) puisse prouver que cette route traverse bien la pile
  # d'authentification. On le vérifie ici aussi, directement.
  test "sans session, la route de tuiles renvoie à la porte d'entrée" do
    with_tile_threshold(1024) { tiled! }
    reset!

    get "/concepts/#{@recording.id}/tiles/0/0/0"
    assert_response :redirect
    assert_includes response.location, "/session/new"
  end

  test "un fichier de pyramide disparu du disque rend 404, pas 500" do
    with_tile_threshold(1024) do
      tiled!
      blob = background.pyramid.blob
      File.delete(blob.service.path_for(blob.key)) if File.exist?(blob.service.path_for(blob.key))

      get concept_tile_path(@recording, 0, 0, 0)
      assert_response :not_found
    end
  end

  test "un utilisateur d'un autre hub ne voit pas la tuile" do
    with_tile_threshold(1024) { tiled! }

    stranger = users(:two)
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: stranger, hub: other_hub).update!(role: "admin")
    sign_in_as stranger
    post switch_hub_path(other_hub)

    get concept_tile_path(@recording, 0, 0, 0)
    assert_response :not_found
  end

  # ── Ce que la vue rend ──────────────────────────────────────────────────
  test "un fond tuilé pose la couche de tuiles et retire le swap detail" do
    with_tile_threshold(1024) do
      tiled!
      background.rotate!(degrees: 117.6)

      get project_conception_editor_path(@design)
      assert_response :success

      assert_select '[data-testid="tile-layer"]' do |elements|
        layer = elements.first
        image = css_select('[data-testid="background-image"]').first
        assert_equal image["transform"], layer["transform"],
                     "la couche de tuiles porte EXACTEMENT la pose de l'image de fond"
        assert_includes layer["transform"], "rotate(117.6 800.0 450.0)"
        assert_equal "117.6", layer["data-rotation-degrees"]
        assert_equal "4096", layer["data-image-width"]
        assert_equal "2048", layer["data-image-height"]
        assert_equal "256", layer["data-tile-size"]
        assert_equal background.tiles["levels"].to_s, layer["data-levels"]
        assert_includes layer["data-tile-url"], "/backgrounds/#{background.id}/tiles/{level}/{tx}/{ty}"
        # Le cache-buster : remplacer le fond change l'URL des tuiles, donc le
        # cache d'un an ne peut pas servir celles de l'image d'avant.
        assert_includes layer["data-tile-url"], "v=#{background.tiles['pyramid_blob_id']}"
        assert layer["clip-path"].present?, "le clip 1600×900 borne la couche comme le slice-fit borne l'image"
      end

      # Les tuiles SUPPLANTENT le swap `detail` : les deux ensemble
      # téléchargeraient 8192 px pour rien.
      assert_select '[data-testid="background-image"]:not([data-detail-src])'
    end
  end

  test "un fond en préparation rend exactement l'écran d'avant" do
    with_tile_threshold(1024) do
      attach_background!
      background.prepare!

      get project_conception_editor_path(@design)
      assert_response :success
      assert_select '[data-testid="tile-layer"]', false, "rien ne doit être posé tant que la pyramide n'est pas prête"
      assert_select '[data-testid="background-image"][data-detail-src]', 1,
                    "le swap detail reste le filet tant que les tuiles ne sont pas là"
      assert_select '[data-testid="tiles-pending"]'
    end
  end

  test "un petit fond ne montre rien du tout de la mécanique de tuiles" do
    attach_background!
    background.prepare!

    get project_conception_editor_path(@design)
    assert_response :success
    assert_select '[data-testid="tile-layer"]', false
    assert_select '[data-testid="tiles-pending"]', false
    assert_select '[data-testid="tiles-stalled"]', false
    assert_select '[data-testid="background-image"][data-detail-src]', 1
  end

  # ── Le repli quand la file n'est pas consommée (D8) ─────────────────────
  test "une attente qui dure propose la génération au lieu de faire patienter" do
    with_tile_threshold(1024) do
      attach_background!
      background.prepare!
      background.update!(tiles: background.tiles.merge(
        "enqueued_at" => 11.minutes.ago.iso8601
      ))

      get project_conception_editor_path(@design)
      assert_response :success
      assert_select '[data-testid="tiles-stalled"]'
      assert_select '[data-testid="tiles-generate"]'
      assert_select '[data-testid="tiles-pending"]', false
    end
  end

  test "l'action de repli rend la main tout de suite et finit par tuiler" do
    with_tile_threshold(1024) do
      attach_background!
      background.prepare!
      clear_enqueued_jobs

      # Le vrai chemin lance un THREAD détaché — ingérable sous fixtures
      # transactionnelles. On le rend synchrone pour prouver l'effet : l'action
      # déclenche bien la génération, et la pyramide finit prête.
      stub_singleton(BackgroundPyramidJob, :start_detached, ->(id) { BackgroundPyramidJob.perform_now(id) }) do
        post concept_tiles_path(@recording)
      end

      assert_response :redirect
      assert_equal I18n.t("flash.concepts.tiles_started"), flash[:notice]
      assert background.tiled?, "la pyramide doit être prête après l'action de repli"

      get concept_tile_path(@recording, 0, 0, 0)
      assert_response :success
    end
  end

  test "l'action de repli refuse poliment un fond qui n'a pas besoin de tuiles" do
    attach_background!
    background.prepare!

    post concept_tiles_path(@recording)
    assert_response :redirect
    assert_equal I18n.t("flash.concepts.tiles_not_applicable"), flash[:alert]
    assert_equal({}, background.tiles)
  end

  test "un utilisateur d'un autre hub ne peut pas déclencher la génération" do
    with_tile_threshold(1024) { attach_background! }

    stranger = users(:two)
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: stranger, hub: other_hub).update!(role: "admin")
    sign_in_as stranger
    post switch_hub_path(other_hub)

    post concept_tiles_path(@recording)
    assert_response :not_found
  end
end
