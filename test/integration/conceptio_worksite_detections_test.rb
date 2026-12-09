require "test_helper"

# ── #1327 (ISC-1396→1401) — DÉTECTER, PUIS PLACER ───────────────────────────
#
# Michael, en visio : « on donne tout ça à Claude, on dit fais-nous ce que tu
# sais quand tu es sûr, et on se retrouve déjà avec un tiers des plantes notées
# […] si après on doit juste confirmer, c'est facile. »
#
# Ce banc tient le geste entier, et surtout sa frontière : **une détection est
# une proposition**. Rien n'atterrit sur le plan sans qu'une personne ait
# cliqué, le contenu posé est le SIEN, et l'incertitude se voit à l'écran.
#
# AUCUN APPEL RÉEL AU MODÈLE. `NovaBrain.request` est bouché — c'est le seul
# point par lequel du HTTP part vers Anthropic — et Immich est un client de
# sonde qui NOTE ce qu'on lui demande. Un banc qui passerait une vraie requête
# coûterait de l'argent à chaque run.
class ConceptioWorksiteDetectionsTest < ActionDispatch::IntegrationTest
  class ClientDeSonde < ImmichClient
    attr_reader :appels

    def initialize(medias: [])
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = medias
      @appels = []
    end

    def configured? = true
    def albums = note(:albums) { [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ] }
    def album(id) = note(:album) { albums.find { |a| a[:id] == id } }
    def album_media(_id) = note(:album_media) { [ @medias, false ] }
    def thumbnail(_id) = note(:thumbnail) { { body: "octets", content_type: "image/jpeg" } }
    def preview(_id) = note(:preview) { { body: "octets", content_type: "image/jpeg" } }

    private

    def note(nom)
      @appels << nom
      yield
    end
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Chantier photo", kind: "design",
                              creator: @user, access: "all_access")
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    # 40 m × 25 m : 0,5 m vaut 0,0125 de large et 0,02 de haut — des chiffres
    # qu'on peut vérifier à la main dans l'assertion de l'éventail.
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    @cassis = palette("Ribes nigrum", "Cassissier", "shrub")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── Le décor ──────────────────────────────────────────────────────────────

  def palette(latin, commun, strate, projet: @design)
    Recording.compose!(bucket: projet, creator: @user,
                       recordable: PaletteItem.new(name: latin, common_name: commun, strata: strate),
                       title: latin).recordable
  end

  def media(id, lat: nil, lng: nil)
    ImmichClient::Media.new(id: id, kind: "IMAGE", duration: nil, caption: nil,
                            taken_at: Time.zone.parse("2026-05-01 10:00"), latitude: lat, longitude: lng)
  end

  def geolocalisee(id) = media(id, lat: 50.3281, lng: 4.8801)

  def avec_immich(medias:, &bloc)
    client = ClientDeSonde.new(medias: medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) { bloc.call(client) }
  end

  # La réponse d'outil qu'aurait rendue l'API, sans l'API.
  def reponse_outil(plants)
    { "stop_reason" => "tool_use", "usage" => { "input_tokens" => 2_400, "output_tokens" => 250 },
      "content" => [ { "type" => "tool_use", "id" => "tu_1", "name" => "report_plants",
                       "input" => { "plants" => plants } } ] }
  end

  def avec_nova(reponses, &bloc)
    file = Array(reponses).dup
    stub_singleton(NovaBrain, :api_key, -> { "cle-de-test" }) do
      stub_singleton(NovaBrain, :pause_before_retry, ->(_a) { nil }) do
        stub_singleton(NovaBrain, :request, ->(_k, _b, **_kw) {
          suivante = file.shift
          raise suivante if suivante.is_a?(Exception)

          suivante
        }, &bloc)
      end
    end
  end

  CASSIS_VU = lambda do |item_id|
    [ { "latin_name" => "Ribes nigrum", "common_name_fr" => "Cassissier", "confidence" => "high",
        "palette_item_ref" => item_id, "bbox" => { "x" => 0.1, "y" => 0.2, "w" => 0.3, "h" => 0.25 } } ]
  end

  # Le geste tel que la visionneuse le pose.
  def detecter(asset_id, medias: [ geolocalisee(asset_id) ], plants: nil, reponses: nil)
    plants ||= CASSIS_VU.call(@cassis.id)
    avec_immich(medias: medias) do
      avec_nova(reponses || [ reponse_outil(plants) ]) do
        post conception_detections_path, params: { concept_id: @concept.id, asset_id: asset_id },
             as: :turbo_stream
      end
    end
  end

  def placer(asset_id, index: 0, medias: [ geolocalisee(asset_id) ])
    avec_immich(medias: medias) do
      post place_conception_detections_path,
           params: { concept_id: @concept.id, asset_id: asset_id, index: index }
    end
  end

  def voir(medias: [ geolocalisee("photo-1") ])
    avec_immich(medias: medias) { get project_worksite_photos_path(@design) }
    assert_response :success
  end

  # ══ 1. « Détecter les espèces sur cette photo » (ISC-1396) ════════════════

  test "l'éditeur détecte : la scène retient le résultat et le stream ne rend QUE ce bloc" do
    detecter("photo-1")
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    assert_includes response.body, "viewer-detections-photo-1", "le stream vise le bloc de CETTE photo"
    assert_includes response.body, "Cassissier"
    assert_includes response.body, "sûre", "la confiance se lit en français, jamais « high »"
    assert_includes response.body, "Placer sur le plan"

    detection = @scene.reload.album_detection_for("photo-1")
    assert_equal @cassis.id, detection["plants"].first["palette_item_id"]
    assert_equal @user.id, detection["by"]
  end

  test "une détection déjà faite s'affiche à l'ouverture de la photo, avec « Relancer »" do
    detecter("photo-1")
    voir

    assert_select "[data-testid=viewer-detections-photo-1]" do
      assert_select "[data-testid=detection-row-0]"
      assert_select "[data-testid=detection-confidence-0]", text: "sûre"
    end
    assert_select "[data-testid=viewer-detect]", 1, "le bouton est unique et sert aussi à relancer"
  end

  test "sur la grille, une photo analysée porte sa marque — et elle seule" do
    detecter("photo-1")
    voir(medias: [ geolocalisee("photo-1"), geolocalisee("photo-2") ])

    assert_select "[data-testid=photo-detected]", 1
    assert_select "[data-testid=photo-detected][data-asset-id=photo-1]", 1
  end

  test "« aucune plante reconnue » est un résultat affiché, jamais une erreur" do
    detecter("photo-1", plants: [])
    assert_response :success
    assert_select "[data-testid=detection-empty-photo-1]", 1
    assert_includes response.body, "Nova ne reconnaît aucune plante"
    assert_not_includes response.body, "pas pu lire la photo"
    assert @scene.reload.album_detection_for("photo-1").present?, "la photo EST analysée : elle ne repassera pas au lot"
  end

  test "l'API en panne : message clair dans la visionneuse, et RIEN de persisté" do
    detecter("photo-1", reponses: [ NovaBrain::ApiError.new(400, "bad request") ])
    assert_response :success
    assert_includes response.body, "pas pu lire la photo"
    assert_empty @scene.reload.album_detections
  end

  test "le lecteur de session ne dépense pas : ni bouton, ni geste" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    voir
    assert_select "[data-testid=viewer-detect]", 0
    assert_select "[data-testid=detect-all]", 0

    detecter("photo-1")
    # Le refus canonique du rôle Lecteur (ISC-503) : 303 + message en HTML, et
    # surtout AUCUN appel payé.
    assert_response :see_other
    assert_empty @scene.reload.album_detections
  end

  test "un chantier d'un AUTRE hub reste en 404, même avec une clé" do
    autre = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: autre).update!(role: "admin")
    ailleurs = Project.create!(hub: autre, name: "Ailleurs", kind: "design", creator: @user, access: "all_access")
    concept_ailleurs = ailleurs.install_tool!(kind: "plan", creator: @user).root_recording

    avec_immich(medias: [ geolocalisee("photo-1") ]) do
      post conception_detections_path, params: { concept_id: concept_ailleurs.id, asset_id: "photo-1" },
           as: :turbo_stream
    end
    assert_response :not_found
  end

  # L'ISOLEMENT NE TIENT PAS QU'À LA DÉTECTION. Une détection est du JSON posé
  # sur la scène : le jour où une scène est dupliquée, un album restauré, ou ce
  # JSON réécrit à la main, l'identifiant de palette qu'il porte peut désigner
  # la palette d'un AUTRE hub. Le placement le résout donc PAR LE DESIGN, et
  # refuse ce qui n'est pas de cette palette-ci — sans quoi le nom de l'item
  # entrerait dans ce chantier par le `species_name` du marqueur.
  test "un identifiant de palette d'un AUTRE hub ne place rien" do
    autre = hubs(:catalunya)
    ailleurs = Project.create!(hub: autre, name: "Ailleurs", kind: "design", creator: @user, access: "all_access")
    etranger = palette("Secretum hortense", "Plante d'ailleurs", "shrub", projet: ailleurs)

    detecter("photo-1")
    detection = @scene.reload.album_detection_for("photo-1")
    detection["plants"][0]["palette_item_id"] = etranger.id
    @scene.remember_detection!(asset_id: "photo-1", payload: detection)

    assert_no_difference -> { PlantMarker.count } do
      placer("photo-1")
    end
    assert_response :see_other
    assert_nil @scene.reload.album_detection_for("photo-1")["plants"][0]["placed_marker_id"]
    assert_not PlantMarker.exists?(species_name: etranger.display_name),
               "le nom d'une palette d'un autre hub n'entre jamais dans ce chantier"
  end

  # ══ 2. « Placer sur le plan » (ISC-1397) ══════════════════════════════════

  test "placer compose UN plant et SON rattachement photo, au nom de la personne qui clique" do
    detecter("photo-1")

    assert_difference [ -> { PlantMarker.count }, -> { WorksitePhotoLink.count } ], 1 do
      placer("photo-1")
    end
    assert_response :see_other

    marqueur = PlantMarker.order(:id).last
    assert_equal @cassis.id, marqueur.palette_item_id
    assert_equal 1, marqueur.number, "le numéro est automatique, comme pour tout plant posé"
    recording = marqueur.recording
    assert_equal @design.id, recording.bucket_id
    assert_equal @concept.id, recording.parent_id, "un sujet isolé est enfant de la SCÈNE"
    assert_equal @user.id, recording.creator_id, "Nova a proposé ; c'est l'humain qui a posé"
    assert Event.exists?(target: recording, action: "placed_from_photo"),
           "l'activité dit d'où vient ce plant"

    lien = WorksitePhotoLink.order(:id).last
    assert_equal "photo-1", lien.asset_id
    assert_equal recording.id, lien.subject_recording_id

    plant = @scene.reload.album_detection_for("photo-1")["plants"].first
    assert_equal recording.id, plant["placed_marker_id"], "rejouer la page ne propose pas de replacer"
  end

  test "la POSITION MANUELLE bat la projection GPS" do
    @scene.place_media!(asset_id: "photo-1", x: 0.25, y: 0.75)
    detecter("photo-1")
    placer("photo-1")

    marqueur = PlantMarker.order(:id).last
    assert_in_delta 0.25, marqueur.x.to_f, 0.0001
    assert_in_delta 0.75, marqueur.y.to_f, 0.0001
  end

  test "sans position manuelle, le plant tombe au point GPS de la photo" do
    detecter("photo-1")
    placer("photo-1")

    # Une seule photo géolocalisée : elle EST le centre de l'album, donc le
    # milieu de la scène.
    marqueur = PlantMarker.order(:id).last
    assert_in_delta 0.5, marqueur.x.to_f, 0.0001
    assert_in_delta 0.5, marqueur.y.to_f, 0.0001
  end

  test "deux plants d'une même photo s'écartent de 0,5 m au lieu de se superposer" do
    deux = CASSIS_VU.call(@cassis.id) +
           [ { "latin_name" => "Ribes nigrum", "common_name_fr" => "Cassissier", "confidence" => "medium",
               "palette_item_ref" => @cassis.id } ]
    # La position AVANT la détection : `place_media!` écrit tout le JSON
    # `album`, donc le faire depuis une instance chargée avant la détection
    # écraserait celle-ci — c'est le test qui serait faux, pas le produit.
    @scene.place_media!(asset_id: "photo-1", x: 0.5, y: 0.5)
    detecter("photo-1", plants: deux)

    placer("photo-1", index: 0)
    placer("photo-1", index: 1)

    premier, second = PlantMarker.order(:id).last(2)
    dx_m = (second.x.to_f - premier.x.to_f) * @scene.width_m.to_f
    dy_m = (second.y.to_f - premier.y.to_f) * @scene.height_m.to_f
    assert_in_delta 0.5, Math.hypot(dx_m, dy_m), 0.01, "l'éventail écarte d'un demi-mètre, pas plus"
  end

  test "une photo SANS position ne propose pas le geste, et le refuse si on le force" do
    detecter("photo-2", medias: [ media("photo-2") ])
    assert_includes response.body, "photo sans position"
    assert_not_includes response.body, "Placer sur le plan"

    assert_no_difference -> { PlantMarker.count } do
      placer("photo-2", medias: [ media("photo-2") ])
    end
    assert_response :see_other
  end

  test "une plante hors palette ne se place pas — elle s'ajoute d'abord à la palette" do
    detecter("photo-1", plants: [ { "latin_name" => "Urtica dioica", "common_name_fr" => "Ortie",
                                    "confidence" => "low", "palette_item_ref" => nil } ])
    assert_includes response.body, "pas dans la palette"
    assert_not_includes response.body, "Placer sur le plan"

    assert_no_difference -> { PlantMarker.count } do
      placer("photo-1")
    end
  end

  test "placer deux fois la même proposition est refusé" do
    detecter("photo-1")
    placer("photo-1")

    assert_no_difference -> { PlantMarker.count } do
      placer("photo-1")
    end
  end

  test "retirer le plant depuis l'éditeur ne casse rien : la détection redevient plaçable" do
    detecter("photo-1")
    placer("photo-1")
    PlantMarker.order(:id).last.recording.trash!

    voir
    assert_select "[data-testid=detection-placed-0]", 0, "le lien vers un plant corbeillé ne se rend plus"
    assert_select "[data-testid=viewer-detections-photo-1] [data-testid=detection-place-0]", 1,
                  "la proposition redevient plaçable, sans qu'on ait nettoyé le JSON"
  end

  # ══ 3. Le lot (ISC-1398) et son coût (ISC-1399) ══════════════════════════

  test "le lot enfile UN job, pose son verrou, et refuse d'être relancé en double" do
    assert_enqueued_jobs 1, only: PlantDetectionBatchJob do
      avec_immich(medias: [ geolocalisee("photo-1") ]) do
        post batch_conception_detections_path, params: { concept_id: @concept.id }
      end
    end
    assert_response :see_other
    assert @scene.reload.detections_batch_running?
    assert @scene.detections_batch["job_id"].present?

    assert_no_enqueued_jobs only: PlantDetectionBatchJob do
      avec_immich(medias: [ geolocalisee("photo-1") ]) do
        post batch_conception_detections_path, params: { concept_id: @concept.id }
      end
    end
  end

  test "un verrou vieux de plus d'une heure est ramassé : un conteneur redéployé ne bloque pas le chantier" do
    @scene.start_detections_batch!(job_id: "mort")
    @scene.update!(album: @scene.album.merge(
      "detections_batch" => @scene.detections_batch.merge("started_at" => 3.hours.ago.iso8601)
    ))

    assert_not @scene.reload.detections_batch_running?
  end

  test "le bouton de lot NOMME sa borne et son prix, et un lot en cours affiche son avancement" do
    voir(medias: [ geolocalisee("photo-1"), geolocalisee("photo-2") ])
    assert_select "[data-testid=detect-all]"
    assert_select "[data-testid=detect-cost]", /€/
    assert_select "[data-testid=detect-all-block]", /2/, "le nombre de photos restantes est dit"

    @scene.start_detections_batch!(job_id: "en-cours", total: 2)
    voir(medias: [ geolocalisee("photo-1"), geolocalisee("photo-2") ])
    assert_select "[data-testid=detect-all]", 0
    assert_select "[data-testid=detect-batch-progress]"
  end

  test "le job est borné à 50, saute ce qui est déjà analysé, et un échec n'arrête pas le lot" do
    medias = Array.new(PlantDetectionBatchJob::LIMIT + 3) { |i| geolocalisee("p#{i}") }
    @scene.remember_detection!(asset_id: "p0", payload: { "at" => Time.current.iso8601, "plants" => [] })

    reponses = Array.new(PlantDetectionBatchJob::LIMIT) { |i| i == 1 ? NovaBrain::ApiError.new(400, "nope") : reponse_outil([]) }
    avec_immich(medias: medias) do
      avec_nova(reponses) do
        PlantDetectionBatchJob.perform_now(concept_recording_id: @concept.id, actor_id: @user.id)
      end
    end

    @scene.reload
    assert_equal PlantDetectionBatchJob::LIMIT + 1, @scene.album_detections.size,
                 "50 par lancement, plus celle qui était déjà là"
    assert_nil @scene.album_detection_for("p52"), "au-delà de la borne, on relance"
    en_echec = @scene.album_detections.values.select { |d| d["error"].present? }
    assert_equal 1, en_echec.size, "l'échec est NOTÉ, et les 49 autres sont allées au bout"
    assert_not @scene.detections_batch_running?, "le verrou se rend, même après un échec"
  end

  test "un lot sur un album illisible ne laisse pas de verrou éternel" do
    @scene.start_detections_batch!(job_id: "x")
    muet = ImmichClient.new(url: nil, api_key: nil) # construit AVANT le bouchon, sinon il s'appelle lui-même
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { muet }) do
      PlantDetectionBatchJob.perform_now(concept_recording_id: @concept.id, actor_id: @user.id)
    end
    assert_not @scene.reload.detections_batch_running?
  end

  # ══ 4. Le coût se voit dans Adminland (ISC-1399) ═════════════════════════

  test "Réglages du hub › Nova isole la ligne « détection d'espèces sur photo »" do
    detecter("photo-1")

    get "/api/v1/my/hub/settings/nova_usage"
    assert_response :success
    taches = JSON.parse(response.body).dig("hub_nova_usage", "by_task").map { |t| t["label"] }
    assert_includes taches, "Détection d'espèces sur photo"
  end

  # ══ 5. Rien ne part vers Immich (ISC-1400) ═══════════════════════════════

  test "le journal du client Immich ne contient que des lectures" do
    client = nil
    avec_immich(medias: [ geolocalisee("photo-1") ]) do |sonde|
      client = sonde
      avec_nova([ reponse_outil(CASSIS_VU.call(@cassis.id)) ]) do
        post conception_detections_path, params: { concept_id: @concept.id, asset_id: "photo-1" },
             as: :turbo_stream
      end
    end
    assert_equal %i[album_media preview], client.appels.uniq.sort
  end
end
