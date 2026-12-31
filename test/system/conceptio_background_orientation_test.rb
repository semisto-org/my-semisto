require "application_system_test_case"

# L'orientation du fond de plan dans un vrai navigateur : le geste est visuel
# (on cale un cliché de drone à l'œil, contre les haies et les bâtiments), donc
# c'est l'APERÇU LIVE qui doit être prouvé ici — le serveur ne voit passer que
# l'angle final, et l'intégration couvre déjà cette part.
class ConceptioBackgroundOrientationTest < ApplicationSystemTestCase
  DJI_XMP = <<~XMP
    <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF><rdf:Description rdf:about="DJI Meta Data"
      drone-dji:GimbalYawDegree="+117.60"
      drone-dji:GimbalPitchDegree="-90.00"
      drone-dji:GpsLatitude="50.3283000"
      drone-dji:GpsLongitude="4.8813000"/></rdf:RDF></x:xmpmeta>
  XMP

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt drone", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording.recordable
    @concept.update!(width_m: 40, height_m: 22.5)
    attach_drone_photo
  end

  # Un VRAI JPEG, porteur d'un vrai segment APP1/XMP. Ces tests rendent la page
  # dans un navigateur, qui va chercher la variante : une fixture bricolée
  # (en-tête JPEG + octets nuls) faisait échouer la génération et masquait le
  # comportement réel derrière une erreur de banc.
  def jpeg_with_xmp(xmp, width: 4000, height: 3000)
    path = Rails.root.join("tmp", "sys_bg_#{SecureRandom.hex(4)}.jpg")
    system("magick -size #{width}x#{height} xc:'#4a7c3f' #{path} 2>/dev/null")
    return nil unless File.exist?(path)

    payload = "http://ns.adobe.com/xap/1.0/\x00".b + xmp.b
    segment = "\xFF\xE1".b + [ payload.bytesize + 2 ].pack("n") + payload
    jpeg = File.binread(path)
    FileUtils.rm_f(path.to_s)
    jpeg[0, 2] + segment + jpeg[2..]
  end

  # #1325 — une scène porte une LISTE de fonds ; c'est le fond regardé qu'on
  # oriente, et l'angle vit sur lui. Le banc change de receveur, pas d'exigence.
  def attach_drone_photo
    body = jpeg_with_xmp(DJI_XMP)
    skip "ImageMagick indisponible" if body.nil?

    @background = @concept.add_background!(
      { io: StringIO.new(body), filename: "DJI_0042.JPG", content_type: "image/jpeg" },
      name: "Drone"
    )
  end

  # Le `transform` porte désormais la pose entière ; à pose neutre, la rotation
  # en est la seule part qui bouge. On lit donc l'angle, pas la chaîne.
  # Le serveur rend `rotate(0.0 800.0 450.0)`, le client `rotate(0 800 450)` :
  # c'est le MÊME angle, écrit par deux plumes. On compare donc un NOMBRE.
  def rotation_of_background
    transform_of_background.to_s[/rotate\(([-\d.]+)/, 1].to_f
  end

  def transform_of_background
    page.evaluate_script("document.querySelector('[data-testid=background-image]').getAttribute('transform')")
  end

  test "the dial turns the background live, and saving keeps the angle" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    # Un seul clic sur le tiroir : le second le REFERMAIT, et l'orientation
    # devenait injoignable. Le tiroir reste ouvert, on descend dedans.
    js_click "[data-testid=view-settings] > summary"
    assert_selector "[data-testid=orientation-panel]"
    assert_in_delta 0.0, rotation_of_background, 0.01
    js_click "[data-testid=orientation-panel] summary"
    screenshot_responsive("orientation-panneau")

    # L'aperçu : la scène tourne SANS aller-retour serveur.
    js_fill "background[rotation]", "137.5"
    assert_in_delta 137.5, rotation_of_background, 0.01
    assert_equal "137.5", find("[data-testid=rotation-degrees]").value,
                 "le champ en degrés suit le curseur"
    screenshot_responsive("orientation-apercu-137")

    # La persistance.
    js_submit "[data-testid=rotation-submit]"
    assert_text "Fond de plan réorienté"
    assert_equal 137.5, @background.reload.rotation.to_f
    assert_in_delta 137.5, rotation_of_background, 0.01
    screenshot_responsive("orientation-enregistre")
  end

  test "the drone suggestion is offered, and only applies when clicked" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    js_click "[data-testid=view-settings] > summary"
    js_click "[data-testid=orientation-panel] summary"

    assert_match(/242[.,]4/, find("[data-testid=rotation-from-drone]").text,
                 "le cap du cliché devient l'angle qui redresse")
    assert_in_delta 0.0, rotation_of_background, 0.01, "rien n'a bougé avant le clic"

    js_click "[data-testid=rotation-from-drone]"
    assert_in_delta 242.4, rotation_of_background, 0.01
    assert_equal "242.4", find("[data-testid=rotation-degrees]").value
    screenshot_responsive("orientation-suggestion-drone")
  end

  test "the nudge buttons step the angle and wrap around zero" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    js_click "[data-testid=view-settings] > summary"
    js_click "[data-testid=orientation-panel] summary"

    js_click "[data-testid=rotate-90]"
    assert_in_delta 90.0, rotation_of_background, 0.01
    js_click "[data-testid=rotate--90]"
    js_click "[data-testid=rotate--90]"
    # 90 − 90 − 90 = −90, qui doit revenir à 270 plutôt que sortir de la plage.
    assert_in_delta 270.0, rotation_of_background, 0.01
  end

  # Caler depuis le vol, de bout en bout : le bouton annonce l'emprise, le clic
  # cale, et l'indicateur d'échelle bascule.
  test "the flight data calibrates the scene in one click" do
    body = jpeg_with_xmp(DJI_XMP.sub(
      "drone-dji:GpsLatitude",
      %(drone-dji:CalibratedFocalLength="3000.0"\n  drone-dji:RelativeAltitude="+80.00"\n  drone-dji:GpsLatitude)
    ))
    skip "ImageMagick indisponible" if body.nil?

    @concept.backgrounds.destroy_all
    @concept.update!(default_background: nil)
    @background = @concept.reload.add_background!(
      { io: StringIO.new(body), filename: "DJI_FLIGHT.JPG", content_type: "image/jpeg" }, name: "Vol"
    )
    @concept.update!(width_m: nil, height_m: nil, calibration: {})

    sign_in_as @user
    visit project_conception_editor_path(@design)

    js_click "[data-testid=view-settings] > summary"
    assert_selector "[data-testid=scale-indicator]", text: /non calée/
    # 142 ET NON 107 (#1190) : le fond est posé en `meet` depuis le 2026-09-02,
    # et #1194 a mis `DroneMetadata#scene_width_m` en accord avec ce cadrage —
    # une photo 4:3 contenue dans une scène 16:9 laisse du terrain hors photo,
    # la scène est donc 33 % plus large que les 106,67 m de la photo. #1194 a
    # rectifié le test de modèle et le test d'intégration, et a oublié CETTE
    # copie-ci de l'oracle, qui gelait l'ancienne valeur.
    assert_selector "[data-testid=calibrate-from-drone]", text: /142 m de large/
    screenshot_responsive("orientation-calage-depuis-vol")

    # En 390 (le plus étroit qu'on vise), ce bouton porte un libellé long : on
    # vérifie qu'il ne pousse rien hors de l'écran.
    page.driver.browser.manage.window.resize_to(390, 844)
    overflow = page.evaluate_script(<<~JS)
      (() => {
        const b = document.querySelector('[data-testid=calibrate-from-drone]')
        const r = b.getBoundingClientRect()
        return { right: Math.round(r.right), left: Math.round(r.left),
                 width: window.innerWidth, docScroll: document.documentElement.scrollWidth }
      })()
    JS
    assert_operator overflow["right"], :<=, overflow["width"], "bouton hors écran : #{overflow.inspect}"
    assert_operator overflow["left"], :>=, 0, "bouton hors écran à gauche : #{overflow.inspect}"
    assert_operator overflow["docScroll"], :<=, overflow["width"], "la page scrolle horizontalement : #{overflow.inspect}"
    page.driver.browser.manage.window.resize_to(*DESKTOP)

    js_click "[data-testid=calibrate-from-drone]"
    assert_text "Échelle calée depuis les données de vol"
    js_click "[data-testid=view-settings] > summary"
    assert_selector "[data-testid=scale-indicator]", text: /échelle calée/
    # Même raison qu'au libellé : ce qu'on cale, c'est l'emprise de la SCÈNE.
    assert_in_delta 142.22, @concept.reload.width_m.to_f, 0.05
    screenshot_responsive("orientation-echelle-calee")
  end

  # Le réglage fin de l'ancrage, à l'écran : la correction que seul l'œil peut
  # faire (GPS drone à quelques mètres près).
  test "the anchor can be nudged by metres once the scene is anchored" do
    grid = Array.new(9) { Array.new(16, 120.0) }
    singleton = WalOnMapClient.singleton_class
    original = WalOnMapClient.method(:fetch_grid)
    singleton.send(:define_method, :fetch_grid) { |**| grid }

    @concept.anchor_and_cache_geo!(lambert_x: 186494.89, lambert_y: 113162.02)

    sign_in_as @user
    visit project_conception_editor_path(@design)
    js_click "[data-testid=data-layers-panel] summary"

    assert_selector "[data-testid=nudge-x]"
    js_fill "data_layers[dx_m]", "4"
    js_fill "data_layers[dy_m]", "-2.5"
    screenshot_responsive("orientation-decalage-ancrage")
    js_submit "[data-testid=nudge-apply]"
    # Le point d'attente d'origine — `assert_text "Calques préparés"` — ne
    # prouvait rien : ce message est DÉJÀ à l'écran, posé par l'étape
    # précédente. L'attente passait donc instantanément et la base se lisait
    # avant que le décalage ait atterri. Sous charge, le test rendait la valeur
    # d'AVANT (186494.89, soit exactement 4 m de moins — le dx demandé).
    #
    # On attend donc le FAIT : l'ancre à sa nouvelle abscisse.
    wait_for_database!("le décalage de l'ancre n'a pas atterri") do
      (@concept.reload.geo["anchor"]["x"].to_f - 186498.89).abs <= 0.01
    end

    assert_in_delta 186498.89, @concept.reload.geo["anchor"]["x"].to_f, 0.01
    assert_in_delta 113159.52, @concept.geo["anchor"]["y"].to_f, 0.01
  ensure
    singleton.send(:define_method, :fetch_grid, original) if original
  end

  # Le fond lourd : la scène charge la version allégée, et ne va chercher le
  # détail QUE si l'on zoome vraiment. Un fond d'ortho fait des centaines de
  # mégapixels — le télécharger d'emblée coûte des secondes et des Go de RAM.
  test "the heavy background loads light, and fetches detail only on deep zoom" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    light = page.evaluate_script("document.querySelector('[data-testid=background-image]').getAttribute('href')")
    detail = page.evaluate_script("document.querySelector('[data-testid=background-image]').dataset.detailSrc")
    assert detail.present?, "une ortho mérite son niveau de détail"
    assert_not_equal detail, light, "au repos, on sert la version légère"

    # Un zoom modéré ne déclenche rien : le détail ne se paie qu'au-delà du
    # seuil. Piloté par le contrôleur — compter sur des clics headless ferait
    # passer ce test pour la mauvaise raison (aucun clic reçu = rien ne bouge).
    page.execute_script(<<~JS)
      const el = document.querySelector('[data-controller~=concept-canvas]')
      const ctrl = window.Stimulus.getControllerForElementAndIdentifier(el, 'concept-canvas')
      ctrl.cam = { x: 0, y: 0, s: 2 }
      ctrl.applyCam()
    JS
    assert_equal light,
                 page.evaluate_script("document.querySelector('[data-testid=background-image]').getAttribute('href')"),
                 "zoom modéré : toujours la version légère"

    # Zoom franc — la substitution attend que le détail soit chargé.
    page.execute_script(<<~JS)
      const el = document.querySelector('[data-controller~=concept-canvas]')
      const ctrl = window.Stimulus.getControllerForElementAndIdentifier(el, 'concept-canvas')
      ctrl.cam = { x: 0, y: 0, s: 5 }
      ctrl.applyCam()
    JS
    # La substitution attend la fin du préchargement : on laisse Capybara
    # patienter au lieu de lire l'attribut dans la foulée.
    assert_selector "[data-testid=background-image][href='#{detail}']", visible: :all, wait: 10
  end

  # Le plafond de zoom bridait à 6 — atteint avant les pixels disponibles sur
  # une ortho de 15 ha. On vérifie qu'on va nettement au-delà.
  test "the canvas zooms far past the old ceiling" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    # Zoom piloté par le contrôleur, pas par 30 clics : un clic headless se
    # perd par intermittence, et un test qui compte sur eux mesure le pilotage
    # plutôt que le plafond.
    reached = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('[data-controller~=concept-canvas]')
        const ctrl = window.Stimulus.getControllerForElementAndIdentifier(el, 'concept-canvas')
        for (let i = 0; i < 30; i++) ctrl.zoomIn()
        return ctrl.cam.s
      })()
    JS
    assert_operator reached, :>, 6, "l'ancien plafond ne doit plus arrêter le zoom"
    assert_operator reached, :<=, 20, "mais il reste un plafond"
  end

  # Ajuster l'échelle à l'œil, sur une scène ancrée : le geste qui manquait
  # pour finir un calage sans repasser par deux points.
  test "the scale can be nudged by percent against the ortho" do
    grid = Array.new(9) { Array.new(16, 120.0) }
    singleton = WalOnMapClient.singleton_class
    original = WalOnMapClient.method(:fetch_grid)
    singleton.send(:define_method, :fetch_grid) { |**| grid }
    @concept.anchor_and_cache_geo!(lambert_x: 186494.89, lambert_y: 113162.02)

    sign_in_as @user
    visit project_conception_editor_path(@design)
    js_click "[data-testid=data-layers-panel] summary"

    assert_selector "[data-testid=scene-width]"
    screenshot_responsive("orientation-ajuster-echelle")

    js_click "[data-testid=rescale--5]"
    assert_text "Échelle ajustée"
    assert_in_delta 38.0, @concept.reload.width_m.to_f, 0.05, "40 m moins 5 %"
  ensure
    singleton.send(:define_method, :fetch_grid, original) if original
  end

  # Le bouton Orientation est le 3e du rail bas : un panneau ancré à gauche
  # sortait de l'écran en mobile. On mesure le panneau OUVERT, pas le bouton.
  test "the panel stays inside the screen on mobile" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    page.driver.browser.manage.window.resize_to(*MOBILE)
    js_click "[data-testid=view-settings] > summary"
    js_click "[data-testid=orientation-panel] summary"

    overflow = page.evaluate_script(<<~JS)
      (() => {
        const r = document.querySelector('[data-testid=orientation-panel] > div').getBoundingClientRect()
        return { left: Math.round(r.left), right: Math.round(r.right), width: window.innerWidth }
      })()
    JS
    assert_operator overflow["right"], :<=, overflow["width"], "le panneau déborde à droite : #{overflow.inspect}"
    assert_operator overflow["left"], :>=, 0, "le panneau déborde à gauche : #{overflow.inspect}"
  ensure
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  # Le GPS du cliché remplit le formulaire d'ancrage : c'est ce qui supprime
  # l'aller-retour manuel vers WalOnMap pour relever des coordonnées.
  test "the shot's own GPS pre-fills the Lambert anchor" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    js_click "[data-testid=data-layers-panel] summary"
    assert_equal "186494.89", find("[data-testid=lambert-x]").value
    assert_equal "113162.02", find("[data-testid=lambert-y]").value
    assert_text "Coordonnées lues dans la photo"
    screenshot_responsive("orientation-ancrage-prerempli")
  end
end
