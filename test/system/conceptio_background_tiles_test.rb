require "application_system_test_case"
require "vips"

# #709 — la pyramide de tuiles dans un VRAI navigateur. Ce qui ne peut se
# prouver qu'ici : que rien ne part sous le seuil de zoom, que des tuiles
# apparaissent au-delà, que le DOM reste borné après un balayage, et que le
# groupe de tuiles suit l'aperçu live d'orientation.
#
# La caméra est pilotée par le CONTRÔLEUR, jamais par des clics : un test qui
# clique trente fois mesure le pilotage et non la fonctionnalité — et peut
# passer pour la mauvaise raison quand aucun clic n'arrive (défaut trouvé et
# corrigé dans ce banc le 2026-08-12). Précédent : le banc d'orientation.
class ConceptioBackgroundTilesTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt tuilé", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording.recordable
    @concept.update!(width_m: 150, height_m: 84)
  end

  # L'ortho de fixture est construite EN RUBY avec ruby-vips — jamais par un
  # appel à `magick`, absent de la production.
  #
  # Elle est TEXTURÉE, et pas seulement colorée : un aplat uni rendrait les
  # captures de PR illisibles (on ne distingue ni les tuiles, ni ce que le zoom
  # apporte). La trame fine à 32 px n'est PAS restituable par `display`
  # (4096 px réduits à 2048) — la voir nette à l'écran prouve visuellement que
  # ce sont bien les tuiles pleine résolution qui sont affichées.
  def ortho_jpeg(width: 4096, height: 2048)
    half = ->(rgb) { Vips::Image.black(width / 2, height / 2).new_from_image(rgb).copy(interpretation: :srgb) }
    base = half.call([ 200, 60, 40 ]).join(half.call([ 60, 160, 70 ]), :horizontal)
               .join(half.call([ 50, 80, 190 ]).join(half.call([ 220, 190, 60 ]), :horizontal), :vertical)
               .cast(:uchar)
    xy = Vips::Image.xyz(width, height)
    gx = xy.extract_band(0)
    gy = xy.extract_band(1)
    fine = ((gx % 32) < 2) | ((gy % 32) < 2)
    coarse = ((gx % 256) < 5) | ((gy % 256) < 5)
    textured = coarse.ifthenelse([ 20, 20, 20 ], fine.ifthenelse([ 245, 245, 245 ], base))
    textured.cast(:uchar).copy(interpretation: :srgb).jpegsave_buffer(Q: 92)
  end

  # Seuil descendu le temps du test : fabriquer une vraie ortho de 8193 px
  # coûterait des secondes par test. Restauré en `ensure` par `stub_singleton`.
  # #1325 — la pyramide appartient au FOND, plus à la scène : le banc change de
  # receveur, pas d'exigence.
  def with_tiles
    stub_singleton(ConceptBackground, :tile_threshold, -> { 1024 }) do
      @background = @concept.backgrounds.create!(name: "Ortho")
      @background.image.attach(io: StringIO.new(ortho_jpeg), filename: "ortho.jpg", content_type: "image/jpeg")
      @background.image.blob.analyze
      @concept.update!(default_background: @background)
      perform_enqueued_jobs { @background.prepare! }
      assert @background.reload.tiled?, "la pyramide doit être prête avant d'ouvrir l'éditeur"
      yield
    end
  end

  # Le pilotage de caméra : on pose l'état et on ré-applique, comme le ferait un
  # geste — sans dépendre d'un clic qui peut se perdre en headless.
  def set_camera(x:, y:, s:)
    page.execute_script(<<~JS, x, y, s)
      (function (x, y, s) {
        const el = document.querySelector('[data-controller~="concept-canvas"]')
        const ctrl = window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
        ctrl.cam = { x: x, y: y, s: s }
        ctrl.applyCam()
      })(arguments[0], arguments[1], arguments[2])
    JS
  end

  # `screenshot_responsive` laisse la fenêtre en taille mobile : chaque test
  # repart du desktop, sinon le rail bas se replie et les panneaux changent.
  def desktop!
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  def tile_count = page.evaluate_script('document.querySelectorAll("[data-tile-key]").length')

  test "les tuiles n'arrivent qu'au zoom, et le DOM reste borné après un balayage" do
    with_tiles do
      desktop!
      sign_in_as @user
      visit project_conception_editor_path(@design)
      assert_selector "[data-testid=tile-layer]", visible: :all

      # Sous le seuil : `display` porte seul l'affichage. Rien ne part — le
      # détail serait invisible de toute façon.
      set_camera(x: 0, y: 0, s: 2)
      assert_no_selector "[data-tile-key]", visible: :all, wait: ATTENTE_SERVEUR
      screenshot_responsive("tuiles-vue-ensemble")

      # Au-delà : les tuiles apparaissent, après le débounce.
      set_camera(x: -1200, y: -700, s: 6)
      assert_selector "[data-tile-key]", visible: :all, wait: ATTENTE_SERVEUR
      assert page.evaluate_script(
        'document.querySelector("[data-tile-key]").getAttribute("href").includes("/tiles/")'
      ), "les tuiles visent bien l'endpoint de tuiles"
      screenshot_responsive("tuiles-zoom")

      # Le balayage : plusieurs positions et plusieurs niveaux d'affilée. Le
      # plafond de 120 est tenu PAR CONSTRUCTION (on prend un niveau plus
      # grossier plutôt que d'inonder le DOM), pas par chance.
      [ [ -400, -200, 4 ], [ -3000, -1500, 8 ], [ -6000, -3000, 12 ],
        [ -900, -400, 5 ], [ -8000, -4000, 18 ] ].each do |x, y, s|
        set_camera(x: x, y: y, s: s)
        sleep 0.4 # le débounce (150 ms) plus la marge du chargement
        assert_operator tile_count, :<=, 120, "le DOM doit rester borné pendant le balayage"
      end

      # Retour à la vue d'ensemble : les tuiles devenues inutiles sont retirées.
      set_camera(x: 0, y: 0, s: 1)
      assert_no_selector "[data-tile-key]", visible: :all, wait: ATTENTE_SERVEUR
    end
  end

  test "l'aperçu live d'orientation tourne les tuiles avec l'image de fond" do
    with_tiles do
      desktop!
      sign_in_as @user
      visit project_conception_editor_path(@design)

      set_camera(x: -1200, y: -700, s: 6)
      assert_selector "[data-tile-key]", visible: :all, wait: ATTENTE_SERVEUR

      # On appelle `apply()` — le point d'entrée UNIQUE de l'aperçu live, celui
      # que le curseur, le champ et les boutons de pas traversent tous. Le banc
      # d'orientation couvre déjà le geste ; ici c'est l'effet sur les tuiles
      # qui est en cause, et le panneau replié du rail bas ne doit pas décider
      # si le test passe.
      page.execute_script(<<~JS)
        (function () {
          const el = document.querySelector('[data-controller~="background-rotation"]')
          window.Stimulus.getControllerForElementAndIdentifier(el, "background-rotation").apply(137.5)
        })()
      JS

      background = page.evaluate_script(
        'document.querySelector("[data-testid=background-image]").getAttribute("transform")'
      )
      tiles = page.evaluate_script(
        'document.querySelector("[data-testid=tile-layer]").getAttribute("transform")'
      )
      # #1325 — le transform porte la pose entière ; à pose neutre, seule la
      # rotation y bouge. Ce qui compte n'a pas changé : les DEUX sont identiques.
      assert_includes background, "rotate(137.5 800 450)"
      assert_equal background, tiles, "les deux montrent la même ortho : elles tournent ensemble"
      assert_equal "137.5", page.evaluate_script(
        'document.querySelector("[data-testid=tile-layer]").dataset.rotationDegrees'
      )
      screenshot_responsive("tuiles-orientation")
    end
  end

  # Le fond sauteur, remonté par Michael le 2026-09-10 : à un cran de zoom
  # précis, tracés et accès se retrouvaient décalés du fond, et restaient
  # décalés tant qu'on zoomait — puis se recalaient en dézoomant sous le seuil.
  # Cause : les tuiles cadraient en `slice` (`Math.max`) alors que l'`<image>`
  # de fond était passée en `meet` le 2026-09-02. Deux rendus du même document,
  # deux échelles : au-dessus de DETAIL_ZOOM, c'est le FOND qui bougeait.
  #
  # L'ortho de fixture fait 4096×2048 dans une scène 1600×900. `meet` la
  # contient : ×0,390625, soit 1600×800 centré (50 unités de marge en haut et
  # en bas). `slice` la couvrirait : ×0,439453, soit 1800×900 débordant de 100
  # unités de chaque côté. Les nombres sont écrits ici plutôt que recalculés —
  # un oracle qui rejoue la formule testée ne prouve rien.
  def tile_geometry
    page.evaluate_script(<<~JS)
      (function () {
        const el = document.querySelector('[data-controller~="concept-canvas"]')
        const geo = window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas").tileGeometry()
        return { s: geo.s, ox: geo.ox, oy: geo.oy }
      })()
    JS
  end

  test "les tuiles cadrent l'ortho exactement comme l'image de fond" do
    with_tiles do
      desktop!
      sign_in_as @user
      visit project_conception_editor_path(@design)
      assert_selector "[data-testid=tile-layer]", visible: :all

      geo = tile_geometry
      assert_in_delta 0.390625, geo["s"], 0.00001, "le cadrage des tuiles doit être celui de l'image : `meet`"
      assert_in_delta 0.0, geo["ox"], 0.01
      assert_in_delta 50.0, geo["oy"], 0.01, "800 unités de haut dans 900 : 50 de marge en haut et en bas"

      # Le cadrage n'est pas recopié, il est LU sur l'image — c'est ce qui
      # empêche les deux de diverger une seconde fois. On retourne l'attribut
      # et la géométrie doit suivre, sans toucher au contrôleur.
      page.execute_script(
        'document.querySelector("[data-testid=background-image]").setAttribute("preserveAspectRatio", "xMidYMid slice")'
      )
      slice = tile_geometry
      assert_in_delta 0.439453, slice["s"], 0.00001, "en `slice`, les tuiles doivent couvrir comme l'image couvre"
      assert_in_delta(-100.0, slice["ox"], 0.01)
      assert_in_delta 0.0, slice["oy"], 0.01
    end
  end

  test "le plafond de zoom s'ouvre sur un fond tuilé" do
    with_tiles do
      desktop!
      sign_in_as @user
      visit project_conception_editor_path(@design)

      max = page.evaluate_script(<<~JS)
        (function () {
          const el = document.querySelector('[data-controller~="concept-canvas"]')
          return window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas").maxZoom()
        })()
      JS
      assert_operator max, :>=, 20, "un fond tuilé ne doit jamais zoomer MOINS loin qu'un fond léger"
    end
  end
end
