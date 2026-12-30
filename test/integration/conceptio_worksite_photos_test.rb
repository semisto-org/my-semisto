require "test_helper"

# 7b.4-V1.x T8 (ISC-529→531, D13) — les photos de chantier. Ce que ce banc tient :
# sans Immich configuré, l'écran le DIT (il ne montre pas un album vide, qui
# ferait douter l'équipe de son propre travail) ; la projection est relative au
# centre de l'album ; et rien n'est jamais écrit dans Immich.
class ConceptioWorksitePhotosTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Chantier photo", kind: "design", creator: @user, access: "all_access")
    @concept_recording = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept_recording.recordable
    @scene.update!(width_m: 40, height_m: 25)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "sans clé Immich, l'écran le dit au lieu de montrer un album vide" do
    get project_worksite_photos_path(@design)
    assert_response :success
    assert_select "[data-testid=immich-not-configured]"
    assert_select "[data-testid=album-select]", 0, "on ne propose pas de choisir un album qu'on ne peut pas lire"
  end

  test "l'album se rattache puis se détache, sans rien écrire dans Immich" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    assert_equal [ "album-123", "Chantier 2026" ], [ @scene.reload.album_id, @scene.album_name ]
    assert @scene.album_synced_at.present?

    patch project_worksite_photos_path(@design), params: { detach: "1" }
    assert_nil @scene.reload.album_id
  end

  test "le calque se décale en mètres, et le décalage se garde" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    patch project_worksite_photos_path(@design), params: { dx_m: "3.5", dy_m: "-2" }
    assert_equal({ "x" => 3.5, "y" => -2.0 }, @scene.reload.album_offset)
  end

  # ── La projection (ISC-530) ───────────────────────────────────────────────
  def media(id, lat:, lng:, kind: "IMAGE", taken_at: Time.zone.parse("2026-05-01 10:00"), caption: nil)
    ImmichClient::Media.new(id: id, kind: kind, duration: nil, taken_at: taken_at,
                            caption: caption, latitude: lat, longitude: lng)
  end

  # Le plan portait des épingles sur un carré gris : sans le fond, impossible de
  # juger si une photo tombe au bon endroit — or c'est TOUT ce qu'on vient y
  # faire. Et le SVG était en 1000×620 alors que les coordonnées sont
  # normalisées sur la scène 1600×900 : les patches y arrivaient étirés.
  test "le plan porte le fond de plan, son orientation, et le format de la scène" do
    # #1325 — le fond est devenu une ligne de liste, et la photo de chantier
    # montre celui PAR DÉFAUT : c'est un document partagé, il ne dépend pas de
    # qui le regarde.
    background = @scene.add_background!({ io: StringIO.new("jpeg"), filename: "plan.jpg", content_type: "image/jpeg" })
    background.rotate!(degrees: 242.4)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    get project_worksite_photos_path(@design)
    assert_response :success
    # `viewBox` garde sa casse (attribut SVG reconnu par le parseur HTML5) —
    # le chercher en `viewbox` ne matche rien.
    assert_select "[data-testid=worksite-plan][viewBox='0 0 1600 900']", 1,
                  "le plan doit avoir le format de la scène, sinon il déforme les patches"
    assert_select "[data-testid=worksite-background]", 1 do |items|
      assert_includes items.first["transform"], "rotate(242.4 800.0 450.0)",
                      "le fond suit l'orientation calée dans l'éditeur"
    end
  end

  test "sans fond attaché, le plan reste lisible et ne réclame rien" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    get project_worksite_photos_path(@design)
    assert_response :success
    assert_select "[data-testid=worksite-plan]"
    assert_select "[data-testid=worksite-background]", false
  end

  test "le centre est la MÉDIANE, pas la moyenne — une photo prise sur la route ne déplace pas le jardin" do
    media_list = [ media("a", lat: 50.3280, lng: 4.8800), media("b", lat: 50.3281, lng: 4.8801),
               media("c", lat: 50.3282, lng: 4.8802), media("loin", lat: 50.5000, lng: 5.2000) ]
    album = WorksiteAlbum.new(concept: @scene, medias: media_list)

    assert_in_delta 50.32815, album.center[:lat], 0.00001
    assert_in_delta 4.88015, album.center[:lng], 0.00001
  end

  test "les épingles se placent en fractions de scène, autour du centre" do
    # Scène de 40 m de large : +10 m à l'est = le quart droit. À 50,33° de
    # latitude, un degré de longitude fait ~71 km ⇒ 10 m ≈ 0,000141°.
    media_list = [ media("ouest", lat: 50.3281, lng: 4.8801 - 0.000141),
               media("centre", lat: 50.3281, lng: 4.8801),
               media("est", lat: 50.3281, lng: 4.8801 + 0.000141) ]
    pins = WorksiteAlbum.new(concept: @scene, medias: media_list).pins

    center = pins.find { |p| p.media.id == "centre" }
    is = pins.find { |p| p.media.id == "est" }
    assert_in_delta 0.5, center.x, 0.02
    assert_in_delta 0.5, center.y, 0.02
    assert_operator is.x, :>, center.x, "l'est est à droite"
    assert_in_delta 0.75, is.x, 0.03, "10 m à l'est sur une scène de 40 m = un quart vers la droite"
  end

  test "un média hors de la scène est COMPTÉ, pas escamoté" do
    media_list = [ media("a", lat: 50.3281, lng: 4.8801), media("b", lat: 50.3281, lng: 4.8802),
               media("loin", lat: 50.4000, lng: 5.0000) ]
    album = WorksiteAlbum.new(concept: @scene, medias: media_list)

    assert_equal 2, album.pins.size
    assert_equal 1, album.out_of_frame, "on dit qu'il en manque un — sinon le calage semble parfait"
  end

  test "sans scène calée, aucune épingle n'est fabriquée" do
    @scene.update!(width_m: nil, height_m: nil)
    album = WorksiteAlbum.new(concept: @scene.reload, medias: [ media("a", lat: 50.3281, lng: 4.8801) ])
    assert_empty album.pins
  end

  test "les médias sans GPS restent listés, à part" do
    album = WorksiteAlbum.new(concept: @scene,
                              medias: [ media("a", lat: 50.3281, lng: 4.8801), media("b", lat: nil, lng: nil) ])
    assert_equal 1, album.located.size
    assert_equal 1, album.unlocated.size
  end

  test "les années disponibles sortent des dates de prise de vue, récentes d'abord" do
    album = WorksiteAlbum.new(concept: @scene, medias: [
      media("a", lat: 50.3281, lng: 4.8801, taken_at: Time.zone.parse("2024-05-01")),
      media("b", lat: 50.3281, lng: 4.8802, taken_at: Time.zone.parse("2026-05-01")),
      media("c", lat: 50.3281, lng: 4.8803, taken_at: Time.zone.parse("2024-09-01"))
    ])
    assert_equal [ 2026, 2024 ], album.years
  end

  # ── Le client (ISC-529) ───────────────────────────────────────────────────
  test "le client se sait non configuré, et refuse d'inventer" do
    client = ImmichClient.new(url: nil, api_key: nil)
    assert_not client.configured?
    assert_raises(ImmichClient::Error) { client.albums }
  end

  test "une légende qui n'est que le nom de fichier n'est pas une légende" do
    client = ImmichClient.new(url: "https://x.test", api_key: "k")
    media = client.send(:to_media, { "id" => "1", "type" => "IMAGE", "originalFileName" => "IMG_7636.HEIC",
                                     "exifInfo" => { "description" => "IMG_7636.HEIC" } })
    assert_nil media.caption

    yes = client.send(:to_media, { "id" => "2", "type" => "IMAGE", "originalFileName" => "IMG_1.HEIC",
                                     "exifInfo" => { "description" => "La haie après taille" } })
    assert_equal "La haie après taille", yes.caption
  end
end
