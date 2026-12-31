require "application_system_test_case"
require "vips"

# #1325 (ISC-1374/1375) — PLUSIEURS FONDS, DANS UN VRAI NAVIGATEUR.
#
# Ce qui ne peut se prouver qu'ici : basculer d'un fond à l'autre ne RECHARGE
# rien (la caméra, la sélection et les croquis restent), et ajuster la pose fait
# bouger le fond SANS bouger un seul objet de la scène. Le serveur ne voit passer
# que l'état final — l'intégration couvre déjà cette part.
class ConceptioBackgroundsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt à deux fonds", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording.recordable
    @concept.update!(width_m: 100, height_m: 56.25)

    # Deux orthos VISIBLEMENT différentes — une claire, une sombre : une capture
    # de PR doit montrer d'un coup d'œil que le fond a changé.
    @clair = @concept.add_background!(
      { io: StringIO.new(ortho_jpeg(base: [ 232, 214, 170 ], trame: [ 120, 150, 90 ])),
        filename: "drone-automne-2025.jpg", content_type: "image/jpeg" },
      name: "Drone automne 2025"
    )
    @sombre = @concept.add_background!(
      { io: StringIO.new(ortho_jpeg(base: [ 38, 52, 40 ], trame: [ 150, 190, 130 ])),
        filename: "drone-ete-2026.jpg", content_type: "image/jpeg" },
      name: "Drone été 2026"
    )
  end

  # Construite EN RUBY avec ruby-vips — jamais par `magick`, absent de la
  # production. Texturée, pour qu'une capture montre le déplacement de la pose.
  def ortho_jpeg(base:, trame:, width: 1600, height: 900)
    background = Vips::Image.black(width, height).new_from_image(base).copy(interpretation: :srgb)
    xy = Vips::Image.xyz(width, height)
    grid = ((xy.extract_band(0) % 100) < 4) | ((xy.extract_band(1) % 100) < 4)
    grid.ifthenelse(trame, background).cast(:uchar).copy(interpretation: :srgb).jpegsave_buffer(Q: 88)
  end

  def desktop! = page.driver.browser.manage.window.resize_to(*DESKTOP)

  def ouvrir_les_parametres!
    js_click "[data-testid=view-settings] > summary"
    assert_selector "[data-testid=view-settings][open]"
  end

  def background_id
    page.evaluate_script('document.querySelector("[data-testid=background-image]").dataset.backgroundId')
  end

  def background_href
    page.evaluate_script('document.querySelector("[data-testid=background-image]").getAttribute("href")')
  end

  def background_transform
    page.evaluate_script('document.querySelector("[data-testid=background-image]").getAttribute("transform")')
  end

  def camera
    page.evaluate_script(<<~JS)
      (function () {
        const el = document.querySelector('[data-controller~="concept-canvas"]')
        return window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas").cam
      })()
    JS
  end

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

  test "basculer de fond ne recharge rien et ne bouge pas la caméra" do
    desktop!
    sign_in_as @user
    visit project_conception_editor_path(@design)

    # #1384 (ISC-1488) — les fonds vivent en tête de « Paramètres de la vue ».
    ouvrir_les_parametres!
    assert_selector "[data-testid=backgrounds]"
    assert_equal @clair.id.to_s, background_id, "on ouvre sur le fond par défaut"
    screenshot_responsive("fonds-clair")

    # Un marqueur posé dans la page : s'il survit, aucun `turbo:load` n'a eu lieu.
    page.execute_script("window.__cn1325 = 'vivant'")
    set_camera(x: -240, y: -120, s: 2.5)
    before = camera

    js_click "[data-testid=background-choose-#{@sombre.id}]"

    assert_equal @sombre.id.to_s, background_id
    assert_equal rails_representation_path(@sombre.source(:display)), background_href
    assert_equal "vivant", page.evaluate_script("window.__cn1325"),
                 "basculer de fond ne recharge PAS la page"
    assert_equal before, camera, "la caméra est en monde 1600×900 : elle ne bouge pas"
    screenshot_responsive("fonds-sombre")

    # ⇧B fait défiler : on revient au premier.
    page.execute_script(<<~JS)
      (function () {
        const el = document.querySelector('[data-controller~="concept-canvas"]')
        window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas").cycleBackground()
      })()
    JS
    assert_equal @clair.id.to_s, background_id, "⇧B fait défiler les fonds"
  end

  test "ajuster la pose bouge le FOND, jamais les objets de la scène" do
    desktop!
    sign_in_as @user
    visit project_conception_editor_path(@design)

    ouvrir_les_parametres!
    js_click "[data-testid=background-menu-#{@sombre.id}] > summary"
    js_click "[data-testid=background-pose-#{@sombre.id}]"
    assert_selector "[data-testid=background-pose-panel]", visible: :all

    # Ouvrir le panneau pose le fond REGARDÉ : on cale ce qu'on voit.
    assert_equal @sombre.id.to_s, background_id
    neutral = background_transform
    assert_includes neutral, "scale(1)"

    js_click "[data-testid=pose-scale-5]"
    js_click "[data-testid=pose-offset--1-0]" # #1384 (ISC-1489) — le pas est d'un mètre
    after = background_transform
    assert_not_equal neutral, after, "le fond bouge en direct"
    assert_selector "[data-testid=pose-scale-value]", text: /105/
    screenshot_responsive("fonds-pose")

    # Le monde — patches, croquis, épingles — ne porte AUCUNE transformation de
    # pose : c'est le fond qui vient à eux, jamais l'inverse.
    world = page.evaluate_script(
      'document.querySelector("[data-concept-canvas-target=world]").getAttribute("transform")'
    )
    assert_no_match(/scale\(1\.05/, world.to_s)

    js_click "[data-testid=pose-reset]"
    assert_equal neutral, background_transform, "« Réinitialiser » rend le cadrage d'origine"
  end
end
