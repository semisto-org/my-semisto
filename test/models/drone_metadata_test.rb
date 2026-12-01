require "test_helper"

# Ce que DJI écrit vraiment dans ses clichés. Le XMP ci-dessous reprend la
# forme réelle d'un Mavic (attributs sur rdf:Description) ; un second cas
# couvre les modèles qui écrivent des éléments enfants.
class DroneMetadataTest < ActiveSupport::TestCase
  DJI_XMP = <<~XMP
    <?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
    <x:xmpmeta xmlns:x="adobe:ns:meta/">
      <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="DJI Meta Data"
          xmlns:drone-dji="http://www.dji.com/drone-dji/1.0/"
          drone-dji:AbsoluteAltitude="+201.63"
          drone-dji:RelativeAltitude="+80.20"
          drone-dji:GimbalYawDegree="+117.60"
          drone-dji:GimbalPitchDegree="-90.00"
          drone-dji:GpsLatitude="50.3283000"
          drone-dji:GpsLongitude="4.8813000"/>
      </rdf:RDF>
    </x:xmpmeta>
    <?xpacket end="w"?>
  XMP

  # Un JPEG plausible : des octets binaires, le paquet XMP, puis du remplissage.
  def blob_with(xmp, padding: 2048)
    io = StringIO.new((+"\xFF\xD8\xFF\xE1").force_encoding(Encoding::BINARY) + xmp.b + ("\x00" * padding).b)
    ActiveStorage::Blob.create_and_upload!(io: io, filename: "DJI_0042.JPG", content_type: "image/jpeg")
  end

  test "reads position and camera heading from a DJI packet" do
    data = DroneMetadata.extract(blob_with(DJI_XMP))

    assert_in_delta 117.60, data.yaw, 0.01
    assert_in_delta(-90.0, data.pitch, 0.01)
    assert_in_delta 80.20, data.altitude, 0.01
    assert_in_delta 50.3283, data.lat, 0.0001
    assert_in_delta 4.8813, data.lon, 0.0001
  end

  # Le cœur de la suggestion : le gimbal yaw est le CAP de la caméra, donc la
  # rotation qui redresse est son opposé, ramené dans 0..360.
  test "north rotation is the opposite of the camera heading" do
    assert_in_delta 242.4, DroneMetadata.extract(blob_with(DJI_XMP)).north_rotation, 0.1
    assert_in_delta 270.0, DroneMetadata.new(yaw: 90).north_rotation, 0.1
    assert_in_delta 90.0, DroneMetadata.new(yaw: -90).north_rotation, 0.1
    assert_in_delta 0.0, DroneMetadata.new(yaw: 0).north_rotation, 0.1
  end

  test "tells a nadir shot from an oblique one" do
    assert DroneMetadata.new(pitch: -90).nadir?
    assert DroneMetadata.new(pitch: -80).nadir?
    assert DroneMetadata.new(pitch: -30).oblique?
    assert_not DroneMetadata.new(pitch: -30).nadir?
    assert_not DroneMetadata.new.nadir?, "sans pitch connu, on n'affirme rien"
  end

  test "projects the shot centre into Lambert 72, and only inside Wallonia" do
    lambert = DroneMetadata.extract(blob_with(DJI_XMP)).lambert
    assert_in_delta 186494.891, lambert[:x], 0.01
    assert_in_delta 113162.018, lambert[:y], 0.01

    assert_nil DroneMetadata.new(lat: 48.8566, lon: 2.3522).lambert, "Paris n'a pas de WalOnMap"
    assert_nil DroneMetadata.new(yaw: 10).lambert, "pas de GPS, pas d'ancrage"
  end

  test "reads the child-element flavour some models write" do
    xmp = <<~XMP
      <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF><rdf:Description>
        <drone-dji:GimbalYawDegree>+45.00</drone-dji:GimbalYawDegree>
        <drone-dji:GimbalPitchDegree>-90.00</drone-dji:GimbalPitchDegree>
      </rdf:Description></rdf:RDF></x:xmpmeta>
    XMP
    data = DroneMetadata.extract(blob_with(xmp))
    assert_in_delta 45.0, data.yaw, 0.01
    assert_in_delta 315.0, data.north_rotation, 0.1
  end

  # ── L'échelle déduite du vol ────────────────────────────────────────────
  # Géométrie pure, sans fichier : à 80 m avec une focale de 3000 px, chaque
  # pixel couvre 80/3000 m ; 4000 px de large font donc 106,67 m au sol.
  def nadir_shot(**overrides)
    DroneMetadata.new(**{ pitch: -90, altitude: 80.0, focal_px: 3000.0,
                          image_width: 4000, image_height: 3000 }.merge(overrides))
  end

  test "ground width comes from altitude over focal length" do
    assert_in_delta 0.0266667, nadir_shot.metres_per_pixel, 0.000001
    assert_in_delta 106.67, nadir_shot.ground_width_m, 0.01
  end

  test "a 35 mm equivalent focal length gives the same geometry" do
    # 24 mm sur du 36 mm de large, à 80 m : 36/24 × 80 = 120 m au sol.
    shot = nadir_shot(focal_px: nil, focal_35mm: 24.0)
    assert_in_delta 120.0, shot.ground_width_m, 0.01
  end

  # Le piège d'échelle : la scène CONTIENT la photo (`meet`, depuis le
  # 2026-09-02). Une 4:3 sur une scène 16:9 ne touche que le haut et le bas ;
  # les bandes latérales sont du terrain hors photo, donc la scène est plus
  # large au sol que la photo. Une panoramique, elle, remplit la largeur.
  test "scene width accounts for the meet fit, not just the photo" do
    # 4:3 sur 16:9 : la hauteur remplit, la largeur laisse deux bandes.
    # 106,67 m de photo sur 1200 unités de scène → 142,22 m sur 1600.
    assert_in_delta 106.67, nadir_shot.ground_width_m, 0.01
    assert_in_delta 142.22, nadir_shot.scene_width_m(1600, 900), 0.01

    # Photo 32:9 : plus large que la scène, elle en fixe la largeur — la scène
    # montre exactement l'emprise de la photo, 213,33 m.
    wide = nadir_shot(image_width: 8000, image_height: 2250)
    assert_in_delta 213.33, wide.ground_width_m, 0.01
    assert_in_delta 213.33, wide.scene_width_m(1600, 900), 0.01

    # Le cas qui a mordu : une scène au rapport EXACT de la photo ne doit rien
    # changer — `meet` et `slice` y coïncident, et c'est le seul rapport où le
    # défaut du 2026-09-02 restait invisible.
    assert_in_delta nadir_shot.ground_width_m, nadir_shot.scene_width_m(1600, 1200), 0.01
  end

  # Une prise oblique n'a pas UNE échelle : elle change d'un bord à l'autre.
  # Proposer un chiffre unique serait un mensonge commode.
  test "an oblique shot refuses to state a scale" do
    assert_nil nadir_shot(pitch: -32).metres_per_pixel
    assert_nil nadir_shot(pitch: -32).scene_width_m(1600, 900)
    assert_nil nadir_shot(pitch: nil).metres_per_pixel, "sans pitch connu, on n'affirme rien"
  end

  test "no altitude or no focal length means no proposal" do
    assert_nil nadir_shot(altitude: nil).ground_width_m
    assert_nil nadir_shot(altitude: 0).ground_width_m
    assert_nil nadir_shot(focal_px: nil, focal_35mm: nil).ground_width_m
  end

  # Le vrai chemin de bout en bout : un JPEG lisible par vips, porteur du XMP
  # DJI avec sa focale calibrée. Prouve que les dimensions sont bien lues.
  test "reads focal length and dimensions from a real image file" do
    path = Rails.root.join("tmp", "drone_scale_probe.jpg")
    system("magick -size 4000x3000 xc:'#4a7c3f' #{path} 2>/dev/null")
    skip "ImageMagick indisponible" unless File.exist?(path)

    xmp = DJI_XMP.sub("drone-dji:GpsLatitude", %(drone-dji:CalibratedFocalLength="3000.0"\n      drone-dji:GpsLatitude))
    payload = "http://ns.adobe.com/xap/1.0/\x00".b + xmp.b
    segment = "\xFF\xE1".b + [ payload.bytesize + 2 ].pack("n") + payload
    jpeg = File.binread(path)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(jpeg[0, 2] + segment + jpeg[2..]),
      filename: "DJI_0042.JPG", content_type: "image/jpeg"
    )

    data = DroneMetadata.extract(blob)
    assert_equal 4000, data.image_width
    assert_equal 3000, data.image_height
    assert_in_delta 3000.0, data.focal_px, 0.01
    # 80,20 m d'altitude (celle du XMP, pas les 80,0 ronds du helper) sur une
    # focale de 3000 px : 4000 × 80,20/3000 = 106,93 m au sol pour la photo,
    # et 142,57 m pour la scène — la 4:3 est contenue en hauteur (`meet`),
    # les bandes latérales sont du terrain qu'elle ne montre pas.
    assert_in_delta 106.93, data.ground_width_m, 0.05
    assert_in_delta 142.57, data.scene_width_m(1600, 900), 0.05
  ensure
    FileUtils.rm_f(path.to_s)
  end

  # Une photo scannée, un cliché de téléphone, un autre drone : on renvoie nil
  # sans lever. La rotation manuelle reste le chemin qui marche toujours.
  test "returns nil for a picture that says nothing" do
    assert_nil DroneMetadata.extract(blob_with("<x:xmpmeta xmlns:x='adobe:ns:meta/'></x:xmpmeta>"))
    assert_nil DroneMetadata.extract(
      ActiveStorage::Blob.create_and_upload!(io: StringIO.new("not an image at all"),
                                            filename: "scan.jpg", content_type: "image/jpeg")
    )
  end
end
