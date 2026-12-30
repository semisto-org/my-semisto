require "test_helper"

# L'orientation du fond de plan : un cliché de drone est pris au cap du vol,
# la scène est nord-haut. On vérifie que la rotation se persiste et se rend,
# que la lecture du cliché ne fait que PROPOSER, et — le point qui compte — que
# tourner un fond déjà calé ne détruit pas l'échelle.
class ConceptioBackgroundOrientationTest < ActionDispatch::IntegrationTest
  DJI_XMP = <<~XMP
    <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF><rdf:Description rdf:about="DJI Meta Data"
      drone-dji:RelativeAltitude="+80.20"
      drone-dji:GimbalYawDegree="+117.60"
      drone-dji:GimbalPitchDegree="-90.00"
      drone-dji:GpsLatitude="50.3283000"
      drone-dji:GpsLongitude="4.8813000"/></rdf:RDF></x:xmpmeta>
  XMP

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design",
                              creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 22.5), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def drone_photo(xmp = DJI_XMP)
    Rack::Test::UploadedFile.new(
      StringIO.new((+"\xFF\xD8\xFF\xE1").force_encoding(Encoding::BINARY) + xmp.b + ("\x00" * 512).b),
      "image/jpeg", true, original_filename: "DJI_0042.JPG"
    )
  end

  def concept = @scene.recordable.reload

  # #1325 — LE FOND EST DEVENU UNE LIGNE DE LISTE. Téléverser passe par
  # `POST /conception/backgrounds` (il AJOUTE, il ne remplace plus), et
  # l'orientation vit sur le fond, pas sur la scène. Le banc change de porte et
  # de receveur ; aucune exigence n'est retirée.
  def upload!(photo)
    post conception_backgrounds_path, params: { concept_id: @scene.id, background: { image: photo } }
  end

  def background = concept.default_background&.reload

  def background_rotation = background&.rotation.to_f

  def plain_background!
    concept.add_background!({ io: StringIO.new("jpeg"), filename: "plan.jpg", content_type: "image/jpeg" })
  end

  def rotate!(degrees)
    patch conception_background_path(background), params: { background: { rotation: degrees } }
  end

  test "a fresh scene has no rotation" do
    assert_nil background, "une scène neuve ne porte aucun fond"
    assert_equal 0.0, background_rotation

    plain_background!
    assert_equal 0.0, background_rotation
    assert_not background.rotated?
  end

  test "rotating persists the angle and renders it on the scene" do
    plain_background!

    rotate!("242.4")
    assert_equal 242.4, background_rotation

    get project_conception_editor_path(@design)
    assert_response :success
    assert_select '[data-testid="background-image"]' do |items|
      assert_includes items.first["transform"], "rotate(242.4 800.0 450.0)",
                      "la rotation reste dans le transform, désormais composée avec la pose"
    end
  end

  # BUG remonté par Michael le 2026-09-02 (design 12, Beauvechain) : un plan
  # importé au format 4:3 s'affichait rogné en haut et en bas — légende, échelle
  # et rose des vents perdues, sans que rien ne le signale.
  #
  # La cause : l'`<image>` du fond était en `slice`, qui REMPLIT le cadre 16:9
  # de la scène en jetant ce qui dépasse. Toute image dont le rapport diffère
  # de 1600×900 y laissait des morceaux.
  #
  # Un fond de plan est un DOCUMENT : on l'a choisi pour ce qu'il montre, et le
  # rogner en silence lui retire ce pour quoi on l'a posé là. Cette garde existe
  # pour qu'un `slice` ne revienne pas par une refonte du canevas.
  test "le fond de plan se montre EN ENTIER, jamais rogné pour remplir le cadre" do
    plain_background!

    get project_conception_editor_path(@design)
    assert_response :success

    assert_select '[data-testid="background-image"][preserveAspectRatio="xMidYMid meet"]', 1,
                  "le fond doit être contenu (meet), pas rogné (slice)"
    assert_select '[data-testid="background-image"][preserveAspectRatio*="slice"]', false,
                  "`slice` rogne l'image : il est interdit sur le fond de plan"
  end

  test "angles outside 0..360 come back into range instead of being refused" do
    plain_background!

    rotate!("-90")
    assert_equal 270.0, background_rotation

    rotate!("725")
    assert_equal 5.0, background_rotation
  end

  # Le point qui pourrait faire mal : la calibration doit survivre. Une
  # rotation conserve les longueurs, donc px_per_m et l'emprise restent vrais.
  test "rotating keeps the scale and the geographic extent intact" do
    plain_background!
    concept.calibrate!(ax: 0.1, ay: 0.5, bx: 0.6, by: 0.5, distance_m: 20)
    before_px, before_w, before_h = concept.px_per_m, concept.width_m, concept.height_m

    rotate!("137")

    assert_equal before_px, concept.px_per_m
    assert_equal before_w, concept.width_m
    assert_equal before_h, concept.height_m
  end

  test "uploading a DJI shot proposes its heading and position, and applies neither" do
    upload!(drone_photo)

    assert_equal 0.0, background_rotation, "la suggestion ne s'applique JAMAIS d'office"
    assert_in_delta 242.4, concept.drone_north_rotation, 0.1
    assert_in_delta 186494.891, concept.drone_lambert["x"], 0.01
    assert_in_delta 113162.018, concept.drone_lambert["y"], 0.01

    get project_conception_editor_path(@design)
    assert_select '[data-testid="rotation-from-drone"][data-degrees="242.4"]'
    # Les coordonnées lues remplissent le formulaire d'ancrage : plus de détour
    # par WalOnMap pour relever des chiffres à la main.
    assert_select '[data-testid="lambert-x"][value="186494.89"]'
    assert_select '[data-testid="lambert-y"][value="113162.02"]'
  end

  test "an oblique shot says so instead of pretending a rotation will do" do
    upload!(drone_photo(DJI_XMP.sub("-90.00", "-32.00")))
    assert concept.drone_oblique?

    get project_conception_editor_path(@design)
    assert_select '[data-testid="oblique-warning"]'
  end

  test "a picture with no metadata still gets the manual dial and no suggestion" do
    upload!(Rack::Test::UploadedFile.new(StringIO.new("just pixels"), "image/jpeg",
                                         true, original_filename: "scan.jpg"))
    assert_nil concept.drone_north_rotation

    get project_conception_editor_path(@design)
    assert_select '[data-testid="rotation-slider"]'
    assert_select '[data-testid="rotation-from-drone"]', false
  end

  # Le fond posé une fois n'était plus remplaçable : les trois formulaires
  # d'upload étaient conditionnés à « aucun fond attaché ». Une photo mal
  # cadrée condamnait donc le projet à la garder.
  # #1325 — téléverser AJOUTE désormais un fond au lieu d'écraser le précédent :
  # « j'ai un autre fond qui est la vue drone de l'automne 2025, puis encore un
  # autre qui est la vue drone de 2026 » (Michael, 2026-09-19). L'exigence
  # d'origine — un fond mal cadré ne condamne pas le projet — tient toujours, et
  # mieux : l'ancien reste disponible.
  test "a second background is added instead of replacing the first" do
    upload!(drone_photo)
    first = concept.backgrounds.first

    get project_conception_editor_path(@design)
    # #1384 (ISC-1488) — l'ajout vit dans la section « Fonds de plan » du
    # panneau « Paramètres de la vue » ; l'ancien `background-upload` y a été fusionné.
    assert_select '[data-testid="background-add"]'
    assert_select '[data-testid="backgrounds"]'

    upload!(drone_photo(DJI_XMP.sub("+117.60", "+42.00")))
    assert_equal 2, concept.backgrounds.count, "le premier fond est toujours là"
    assert_equal first.id, concept.default_background_id, "le défaut ne change pas tout seul"
    assert_in_delta 318.0, concept.backgrounds.last.drone_north_rotation, 0.1,
                    "les métadonnées suivent chaque photo"
  end

  # Remplacer l'image ne recalcule pas l'échelle — elle vit sur la scène. Le
  # dire à l'écran évite d'attendre d'un ré-upload qu'il recale la superposition.
  test "adding warns that the scale is not recomputed" do
    plain_background!
    concept.calibrate!(ax: 0.1, ay: 0.5, bx: 0.6, by: 0.5, distance_m: 20)

    get project_conception_editor_path(@design)
    assert_select '[data-testid="replace-keeps-scale"]'

    upload!(drone_photo)
    assert_equal 40.0, concept.width_m.to_f, "l'échelle survit au remplacement"
  end

  # ── Caler depuis le vol ────────────────────────────────────────────────
  # Une vraie image (vips doit pouvoir lire ses dimensions) portant un XMP DJI
  # complet : altitude, focale calibrée, prise à la verticale.
  def flight_photo(xmp_extra: %(drone-dji:CalibratedFocalLength="3000.0"), pitch: "-90.00")
    path = Rails.root.join("tmp", "flight_probe_#{SecureRandom.hex(4)}.jpg")
    system("magick -size 4000x3000 xc:'#4a7c3f' #{path} 2>/dev/null")
    return nil unless File.exist?(path)

    xmp = <<~XMP
      <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF><rdf:Description rdf:about="DJI Meta Data"
        drone-dji:RelativeAltitude="+80.00"
        drone-dji:GimbalYawDegree="+117.60"
        drone-dji:GimbalPitchDegree="#{pitch}"
        #{xmp_extra}
        drone-dji:GpsLatitude="50.3283000"
        drone-dji:GpsLongitude="4.8813000"/></rdf:RDF></x:xmpmeta>
    XMP
    payload = "http://ns.adobe.com/xap/1.0/\x00".b + xmp.b
    segment = "\xFF\xE1".b + [ payload.bytesize + 2 ].pack("n") + payload
    jpeg = File.binread(path)
    FileUtils.rm_f(path.to_s)
    Rack::Test::UploadedFile.new(StringIO.new(jpeg[0, 2] + segment + jpeg[2..]),
                                 "image/jpeg", true, original_filename: "DJI_FLIGHT.JPG")
  end

  test "a nadir shot proposes its own scale, and calibrates in one click" do
    photo = flight_photo
    skip "ImageMagick indisponible" if photo.nil?
    upload!(photo)

    # 4000 px de large, 80 m d'altitude, focale 3000 px → 106,67 m au sol pour
    # la PHOTO. La scène en montre plus : le fond est cadré en `meet` (2026-09-02),
    # donc la 4:3 est contenue en hauteur et les bandes latérales sont du terrain
    # hors photo — 142,22 m d'un bord à l'autre de la scène.
    assert_in_delta 142.22, concept.drone_scene_width_m, 0.05
    assert_equal 40.0, concept.width_m.to_f, "rien n'est calé tant qu'on n'a pas cliqué"

    get project_conception_editor_path(@design)
    assert_select '[data-testid="calibrate-from-drone"]', text: /142 m de large, pris à 80 m/

    patch concept_path(@scene), params: { concept: { calibrate_from_drone: "1" } }
    assert_in_delta 142.22, concept.width_m.to_f, 0.05
    assert_in_delta 80.0, concept.height_m.to_f, 0.05, "la scène garde son ratio 16:9"
    assert_equal "drone", concept.calibration["source"]
  end

  # L'oblique ne propose rien : son échelle change d'un bord à l'autre.
  test "an oblique shot offers no automatic scale" do
    photo = flight_photo(pitch: "-32.00")
    skip "ImageMagick indisponible" if photo.nil?
    upload!(photo)

    assert_nil concept.drone_scene_width_m
    get project_conception_editor_path(@design)
    assert_select '[data-testid="calibrate-from-drone"]', false
  end

  # Sans focale, pas de géométrie possible — le calage manuel reste la voie.
  test "a shot without focal length keeps the manual dial only" do
    photo = flight_photo(xmp_extra: "")
    skip "ImageMagick indisponible" if photo.nil?
    upload!(photo)

    assert_nil concept.drone_scene_width_m
    get project_conception_editor_path(@design)
    assert_select '[data-testid="scale-indicator"]'
    assert_select '[data-testid="calibrate-from-drone"]', false
  end

  # ── Le réglage fin de l'ancrage ────────────────────────────────────────
  # Le GPS d'un drone sans RTK dérive de quelques mètres : la correction est
  # visuelle, pas calculable. Lambert 72 étant métrique, un mètre saisi est un
  # mètre au sol — est = X croissants, nord = Y croissants.
  def with_grid_stub(grid)
    singleton = WalOnMapClient.singleton_class
    original = WalOnMapClient.method(:fetch_grid)
    singleton.send(:define_method, :fetch_grid) { |**| grid }
    yield
  ensure
    singleton.send(:define_method, :fetch_grid, original)
  end

  test "nudging the anchor moves the scene east and north by the metres given" do
    grid = Array.new(9) { Array.new(16, 120.0) }
    with_grid_stub(grid) do
      patch conception_data_layers_path, params: {
        concept_id: @scene.id, data_layers: { lambert_x: "186494.89", lambert_y: "113162.02" }
      }
      assert concept.geo_anchored?

      patch conception_data_layers_path, params: {
        concept_id: @scene.id, data_layers: { dx_m: "3.5", dy_m: "-2" }
      }
    end

    assert_in_delta 186498.39, concept.geo["anchor"]["x"].to_f, 0.01, "3,5 m vers l'est"
    assert_in_delta 113160.02, concept.geo["anchor"]["y"].to_f, 0.01, "2 m vers le sud"
  end

  test "the nudge form only shows once the scene is anchored" do
    get project_conception_editor_path(@design)
    assert_select '[data-testid="nudge-x"]', false, "rien à décaler tant que rien n'est ancré"

    with_grid_stub(Array.new(9) { Array.new(16, 120.0) }) do
      patch conception_data_layers_path, params: {
        concept_id: @scene.id, data_layers: { lambert_x: "186494.89", lambert_y: "113162.02" }
      }
    end

    get project_conception_editor_path(@design)
    assert_select '[data-testid="nudge-x"]'
    assert_select '[data-testid="nudge-y"]'
    assert_select '[data-testid="nudge-apply"]'
  end

  # ── L'ajustement d'échelle ─────────────────────────────────────────────
  test "the scene width can be set outright, and the ratio follows" do
    patch concept_path(@scene), params: { concept: { scene_width_m: "101.5" } }

    assert_in_delta 101.5, concept.width_m.to_f, 0.01
    assert_in_delta 57.09, concept.height_m.to_f, 0.05, "la scène garde son ratio 16:9"
    assert_in_delta 15.76, concept.px_per_m, 0.05
  end

  test "percent steps stretch or shrink the scene from where it is" do
    patch concept_path(@scene), params: { concept: { scene_width_m: "100" } }

    patch concept_path(@scene), params: { concept: { rescale_percent: "5" } }
    assert_in_delta 105.0, concept.width_m.to_f, 0.01

    patch concept_path(@scene), params: { concept: { rescale_percent: "-5" } }
    assert_in_delta 99.75, concept.width_m.to_f, 0.01, "−5 % de 105, pas un retour à 100"
  end

  # L'ajustement d'échelle se fait EN COMPARANT à l'ortho : il n'a donc de sens
  # que sur une scène ancrée, aux côtés d'« Ajuster la position ».
  test "the rescale controls appear on an anchored, calibrated scene" do
    with_grid_stub(Array.new(9) { Array.new(16, 120.0) }) do
      patch conception_data_layers_path, params: {
        concept_id: @scene.id, data_layers: { lambert_x: "186494.89", lambert_y: "113162.02" }
      }
    end

    get project_conception_editor_path(@design)
    assert_select '[data-testid="scene-width"]'
    assert_select '[data-testid="rescale-5"]'
    assert_select '[data-testid="rescale--5"]'

    concept.update!(width_m: nil, height_m: nil)
    get project_conception_editor_path(@design)
    assert_select '[data-testid="scene-width"]', false, "rien à ajuster tant que rien n'est calé"
  end

  test "rescaling an uncalibrated scene is refused instead of inventing a width" do
    concept.update!(width_m: nil, height_m: nil)
    assert_raises(ActiveRecord::RecordInvalid) { concept.rescale_by!(5) }
  end

  test "nudging without an anchor is refused instead of inventing a centre" do
    assert_raises(ActiveRecord::RecordInvalid) { concept.nudge_anchor!(dx_m: 5, dy_m: 5) }
  end

  # ── Le poids du fond ───────────────────────────────────────────────────
  # Une ortho de 15 ha fait des centaines de mégapixels. Servir l'original,
  # c'est demander au navigateur de décoder 4 octets par pixel — des Go de RAM
  # pour remplir une scène de 1600×900.
  def big_photo(width: 4000, height: 3000)
    path = Rails.root.join("tmp", "ortho_#{SecureRandom.hex(4)}.jpg")
    system("magick -size #{width}x#{height} xc:'#4a7c3f' #{path} 2>/dev/null")
    return nil unless File.exist?(path)
    file = Rack::Test::UploadedFile.new(path.to_s, "image/jpeg", original_filename: "ortho.jpg")
    [ file, path ]
  end

  test "the scene serves a light variant, never the original" do
    photo, path = big_photo
    skip "ImageMagick indisponible" if photo.nil?
    upload!(photo)

    get project_conception_editor_path(@design)
    src = css_select('[data-testid="background-image"]').first["href"]
    assert_match %r{/representations/}, src,
                 "le fond doit passer par une variante, pas par le blob d'origine"
    assert_no_match %r{/blobs/redirect/[^?]+/ortho\.jpg\z}, src
  ensure
    FileUtils.rm_f(path.to_s) if path
  end

  # Le second niveau n'est proposé que s'il a des pixels à donner : sous
  # 2048 px, la variante légère porte déjà toute l'image.
  test "the detail level is offered only when the original is big enough" do
    photo, path = big_photo(width: 4000, height: 3000)
    skip "ImageMagick indisponible" if photo.nil?
    upload!(photo)

    get project_conception_editor_path(@design)
    assert css_select('[data-testid="background-image"]').first["data-detail-src"].present?,
           "une ortho de 4000 px mérite son niveau de détail"
  ensure
    FileUtils.rm_f(path.to_s) if path
  end

  test "a small photo gets no detail level to download" do
    photo, path = big_photo(width: 1200, height: 900)
    skip "ImageMagick indisponible" if photo.nil?
    upload!(photo)

    get project_conception_editor_path(@design)
    assert_nil css_select('[data-testid="background-image"]').first["data-detail-src"],
               "inutile de proposer un détail qui n'existe pas"
  ensure
    FileUtils.rm_f(path.to_s) if path
  end

  # Un fichier qu'ActiveStorage ne sait pas transformer ne doit pas laisser un
  # cadre vide : on retombe sur l'original.
  test "an untransformable file falls back to the original instead of nothing" do
    background = concept.add_background!({ io: StringIO.new("not an image"), filename: "plan.xyz",
                                     content_type: "application/octet-stream" })
    assert_equal background.image, background.source(:display)
    assert_equal background.image.blob.id, concept.reload.background_source(:display).blob.id,
                 "la délégation de la scène rend le fond par défaut, telle quelle"
    assert_not background.detail_useful?
  end

  # Le rôle Lecteur (bascule de session, T7b) bloque déjà le fond et le calage.
  # L'orientation est du même bois : elle modifie le plan, elle doit tomber
  # sous la même garde — sinon un lecteur réoriente le projet de tout le monde.
  test "a reader cannot reorient the background" do
    plain_background!
    background.rotate!(degrees: 30)
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    rotate!("180")

    assert_equal 30.0, background_rotation, "le lecteur n'a pas tourné le fond"
  end
end
