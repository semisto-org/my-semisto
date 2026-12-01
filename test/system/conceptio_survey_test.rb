require "application_system_test_case"

# #752 — L'ARPENTAGE DANS UN VRAI NAVIGATEUR : la marche simulée aux 4 Sources.
#
# `navigator.geolocation` est remplacé par un rejoueur qui déroule une marche
# connue — c'est la seule sonde qui prouve la chaîne entière : permission →
# `watchPosition` → affine servie par le serveur → tracé live → arrêt → calque
# `track` en base. Le GPS réel et la vraie marche restent hors de portée d'un
# banc headless : ils sont listés comme non testés.
#
# Le stub est posé APRÈS le chargement de la page et AVANT le clic : le
# contrôleur ne touche à `navigator.geolocation` que dans `start()`.
class ConceptioSurveyTest < ApplicationSystemTestCase
  LAT = 50.3283
  LON = 4.8813
  WIDTH_M = 400.0
  HEIGHT_M = 225.0

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, hub: @hub, interface: "conceptio")

    @design = Project.create!(hub: @hub, name: "Les 4 Sources", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    @anchor_x, @anchor_y = Lambert72.from_wgs84(lat: LAT, lon: LON)
    @concept.recordable.update!(
      width_m: WIDTH_M, height_m: HEIGHT_M,
      geo: { "anchor" => { "x" => @anchor_x, "y" => @anchor_y },
             "grid" => [ [ 120.0, 121.0, 122.0 ], [ 121.0, 122.0, 123.0 ], [ 122.0, 123.0, 124.0 ] ] }
    )
  end

  # Une boucle carrée de 80 m de côté autour de l'ancrage : quatre côtés de
  # seize pas de 5 m — le tour d'une parcelle, tel qu'on le marche avec le
  # client. 64 points, tous dans l'emprise du plan.
  def loop_walk
    corners = [ [ -40, -40, 5, 0 ], [ 40, -40, 0, 5 ], [ 40, 40, -5, 0 ], [ -40, 40, 0, -5 ] ]
    corners.flat_map do |x0, y0, sx, sy|
      16.times.map do |i|
        lat, lon = GeoAffine.wgs84_of(@anchor_x + x0 + sx * i, @anchor_y + y0 + sy * i)
        [ lat, lon ]
      end
    end
  end

  def stub_geolocation!(fixes)
    page.execute_script(<<~JS, fixes)
      const fixes = arguments[0]
      Object.defineProperty(navigator, "geolocation", {
        configurable: true,
        value: {
          watchPosition(success) {
            let i = 0
            const id = setInterval(() => {
              if (i >= fixes.length) return clearInterval(id)
              const [lat, lon] = fixes[i]
              success({ coords: { latitude: lat, longitude: lon, accuracy: 4 },
                        timestamp: Date.now() + i * 1000 })
              i += 1
            }, 8)
            return id
          },
          clearWatch(id) { clearInterval(id) }
        }
      })
      // Chrome headless n'a pas de Screen Wake Lock : on le simule pour que la
      // sonde mesure l'arpentage, pas l'avertissement d'un navigateur de test.
      navigator.wakeLock = { request: () => Promise.resolve({ release: () => Promise.resolve() }) }
    JS
  end

  test "a simulated walk at Les 4 Sources draws live and lands as a track layer" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    assert_selector "[data-testid=survey-panel]"

    find("[data-testid=survey-panel] summary").click
    assert_selector "[data-testid=survey-start]"
    stub_geolocation!(loop_walk)

    find("[data-testid=survey-start]").click

    # Le tracé LIVE : le contrôleur peint dans le calque de scène au fil des
    # points, sans un aller-retour serveur.
    assert_selector "[data-testid=survey-live] path", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=survey-indicator]"
    assert_text(/\d+ points · \d+:\d\d/)

    # Capture pendant que ça tourne : c'est l'état que Michael verra sur le
    # terrain, un tracé bleu qui s'allonge.
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.driver.browser.manage.window.resize_to(1440, 900)
    page.save_screenshot(dir.join("752-arpentage-1440.png").to_s)

    # On laisse la marche se dérouler, puis on enregistre.
    assert_selector "[data-testid=survey-count]", text: "64 points", wait: ATTENTE_SERVEUR

    assert_difference -> { Recording.where(recordable_type: "SketchLayer").count }, 1 do
      find("[data-testid=survey-stop]").click
      assert_selector "[data-testid=sketch-panel]", wait: ATTENTE_SERVEUR
      assert_selector "[data-sketch-layer]", wait: ATTENTE_SERVEUR
    end

    layer = Recording.where(recordable_type: "SketchLayer").order(:id).last
    assert_equal "track", layer.recordable.kind
    assert_match(/\AArpentage /, layer.recordable.name)
    assert layer.recordable.strokes.any?, "le calque porte le chemin marché"
    # Les points sont dans la scène, et ce sont des nombres — pas des chaînes.
    layer.recordable.strokes.first["points"].each do |x, y, _p|
      assert x.between?(0, 1) && y.between?(0, 1)
    end

    # LE TRACÉ NE SE LISSE PAS. perfect-freehand rend un contour REMPLI
    # (`fill=couleur`, `stroke=none`) en arrondissant les angles ; un chemin
    # géoréférencé sort en polyligne exacte, `fill=none` + `stroke`.
    assert_selector "[data-sketch-layer='#{layer.id}'] path[fill='none'][stroke='#{SurveyTrack::INK}']"

    # Le calque hérite du panneau des croquis : œil, renommage, suppression.
    find("[data-testid=sketch-panel] summary").click
    assert_selector "[data-testid=sketch-row-#{layer.id}]"
    assert_selector "[data-testid=sketch-eye-#{layer.id}]"
    assert_selector "[data-testid=sketch-remove-#{layer.id}]"
    page.save_screenshot(dir.join("752-arpentage-calque-1440.png").to_s)

    # La variante tablette : c'est l'appareil qu'on emporte sur le terrain.
    page.driver.browser.manage.window.resize_to(834, 1112)
    visit project_conception_editor_path(@design)
    assert_selector "[data-testid=survey-panel]"
    find("[data-testid=survey-panel] summary").click
    assert_selector "[data-testid=survey-start]"
    page.save_screenshot(dir.join("752-arpentage-834.png").to_s)
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  test "a plan without a geographic anchor says why it cannot be surveyed" do
    @concept.recordable.update!(geo: {})

    sign_in_as @user
    visit project_conception_editor_path(@design)

    find("[data-testid=survey-panel] summary").click
    assert_selector "[data-testid=survey-not-anchored]"
    assert_no_selector "[data-testid=survey-start]"
  end
end
