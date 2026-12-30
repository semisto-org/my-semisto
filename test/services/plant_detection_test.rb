require "test_helper"

# ── #1327 (ISC-1395/1400) — LE SERVICE DE DÉTECTION, SANS UN OCTET DE RÉSEAU ─
#
# Ce banc tient trois choses, et la première conditionne les deux autres.
#
# 1. AUCUN APPEL RÉEL AU MODÈLE, JAMAIS. `NovaBrain.request` est le SEUL point
#    par lequel du HTTP part vers Anthropic (`post` l'enveloppe de réessais,
#    `structured` l'appelle par `post`) : le boucher ici ferme la porte entière.
#    Un banc qui passerait une vraie requête coûterait de l'argent à chaque run
#    et rendrait la suite dépendante d'un service tiers — c'est un défaut, pas
#    un détail. On boucher `api_key` par-dessus, pour que le chemin testé soit
#    celui de la production (clé présente) et non le repli « pas configuré ».
#
# 2. CE QUI PART DANS LA REQUÊTE. Tout se mesure sur le CORPS RÉELLEMENT ÉMIS :
#    c'est le seul endroit où « ni GPS, ni nom de personne, ni nom de projet »
#    cesse d'être une intention (ISC-1400).
#
# 3. CE QU'ON FAIT D'UNE RÉPONSE. Le schéma d'outil est une demande, pas une
#    garantie : confiance hors liste, bbox hors cadre, identifiant de palette
#    inventé — rien de tout ça ne doit atteindre la scène.
class PlantDetectionTest < ActiveSupport::TestCase
  # Le client Immich de sonde : il HÉRITE du vrai (ce sont les méthodes du
  # produit qu'on éprouve) et NOTE ce qu'on lui demande. C'est ce journal qui
  # rend « rien n'est jamais écrit dans Immich » vérifiable au lieu
  # qu'affirmable.
  class ClientDeSonde < ImmichClient
    attr_reader :appels

    def initialize(apercu: { body: "octets-jpeg", content_type: "image/jpeg" })
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @apercu = apercu
      @appels = []
    end

    def configured? = true
    def preview(_asset_id) = note(:preview) { @apercu }
    def thumbnail(_asset_id) = note(:thumbnail) { @apercu }

    private

    def note(name)
      @appels << name
      yield
    end
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @design = Project.create!(hub: @hub, name: "Chantier Beauvechain", kind: "design",
                              creator: @user, access: "all_access")
    @concept_recording = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept_recording.recordable
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    @cassis = palette("Ribes nigrum", "Cassissier", "shrub")
    @pommier = palette("Malus domestica", "Pommier", "canopy")
  end

  def palette(latin, shared, layer)
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: PaletteItem.new(name: latin, common_name: shared, strata: layer),
                       title: latin).recordable
  end

  # Une photo GÉOLOCALISÉE, exprès : le test « la requête ne porte pas de GPS »
  # ne prouve rien si la photo n'en a pas.
  def media(id = "photo-1")
    ImmichClient::Media.new(id: id, kind: "IMAGE", duration: nil,
                            taken_at: Time.zone.parse("2026-05-01 10:00"),
                            caption: "Michael devant la haie", latitude: 50.3281, longitude: 4.8801)
  end

  # ── Le double de l'API : on rend des réponses préparées, on garde les corps ──

  def reponse_outil(input, usage: { "input_tokens" => 2_400, "output_tokens" => 300 })
    { "stop_reason" => "tool_use", "usage" => usage,
      "content" => [ { "type" => "tool_use", "id" => "tu_1", "name" => "report_plants", "input" => input } ] }
  end

  # `reponses` accepte des Hash (réponse rendue) ou des exceptions (levées).
  def avec_api(answers, client: ClientDeSonde.new)
    the_body = []
    file = Array(answers).dup
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) do
      stub_singleton(NovaBrain, :api_key, -> { "cle-de-test" }) do
        # Les pauses de réessai ne servent à rien ici et coûteraient 2 s par run.
        stub_singleton(NovaBrain, :pause_before_retry, ->(_a) { nil }) do
          stub_singleton(NovaBrain, :request, ->(_key, body, **_kw) {
            the_body << Marshal.load(Marshal.dump(body))
            following = file.shift
            raise following if following.is_a?(Exception) || (following.is_a?(Class) && following <= Exception)

            following
          }) { yield the_body, client }
        end
      end
    end
    the_body
  end

  def detecter(media_to_read = media) = PlantDetection.run(media: media_to_read, concept: @scene, actor: @user)

  # ══ 1. Le chemin nominal ══════════════════════════════════════════════════

  test "deux plantes dont une matchée : hash normalisé, usage compté, scène écrite" do
    input = { "plants" => [
      { "latin_name" => "Ribes nigrum", "common_name_fr" => "Cassissier", "confidence" => "high",
        "palette_item_ref" => @cassis.id, "bbox" => { "x" => 0.1, "y" => 0.2, "w" => 0.3, "h" => 0.25 },
        "note" => "feuilles palmées nettes" },
      { "latin_name" => "Urtica dioica", "common_name_fr" => "Ortie", "confidence" => "medium",
        "palette_item_ref" => nil, "bbox" => { "x" => 0.6, "y" => 0.6, "w" => 0.2, "h" => 0.2 } }
    ] }

    detection = nil
    assert_difference -> { NovaUsageEvent.count }, 1 do
      avec_api([ reponse_outil(input) ]) { detection = detecter }
    end

    assert_equal 2, detection["plants"].size
    matched, free = detection["plants"]
    assert_equal @cassis.id, matched["palette_item_id"]
    assert_equal "shrub", matched["palette_strata"], "la strate voyage avec la détection, pas en requête d'affichage"
    assert_equal "high", matched["confidence"]
    assert_nil matched["placed_marker_id"], "une détection n'a rien posé sur le plan"
    assert_nil free["palette_item_id"], "hors palette = dit tel quel, jamais raccroché de force"

    # La persistance est clée par l'identifiant IMMICH — le seul contrat.
    written = @scene.reload.album_detection_for("photo-1")
    assert_equal detection, written
    assert_equal @user.id, written["by"]
    assert_equal NovaBrain::MODEL, written["model"]
    assert Time.zone.parse(written["at"]).present?

    event = NovaUsageEvent.order(:id).last
    assert_equal PlantDetection::TASK, event.task, "Adminland doit pouvoir isoler la ligne"
    assert_equal @hub.id, event.hub_id
    assert_equal @design.id, event.project_id
    assert_equal @user.id, event.user_id
    assert event.cost_usd.positive?, "un appel qui a consommé des tokens a un coût"
  end

  test "relancer REMPLACE la détection au lieu d'en empiler une seconde" do
    avec_api([ reponse_outil({ "plants" => [ { "latin_name" => "Ribes nigrum", "confidence" => "low" } ] }) ]) { detecter }
    avec_api([ reponse_outil({ "none" => true, "plants" => [] }) ]) { detecter }

    assert_equal 1, @scene.reload.album_detections.size
    assert_empty @scene.album_detection_for("photo-1")["plants"]
  end

  test "« aucune plante » est un RÉSULTAT, pas une erreur" do
    detection = nil
    avec_api([ reponse_outil({ "none" => true, "plants" => [ { "latin_name" => "Bruit" } ] }) ]) { detection = detecter }

    assert_empty detection["plants"], "none: true prime sur une liste rendue quand même"
    assert @scene.reload.album_detection_for("photo-1").present?, "un résultat vide se persiste : la photo EST analysée"
  end

  # ══ 2. Ce qui part dans la requête (ISC-1400) ═════════════════════════════

  test "la requête ne porte QUE la photo et la palette — ni GPS, ni personne, ni projet" do
    body = avec_api([ reponse_outil({ "plants" => [] }) ]) { detecter }
    sent = body.first
    text = JSON.generate(sent.except(:messages)) +
            JSON.generate(sent[:messages].map { |m| Array(m[:content]).map { |b| b.is_a?(Hash) ? b.except(:source) : b } })

    assert_not_includes text, "50.328", "aucune latitude ne doit partir"
    assert_not_includes text, "4.880", "aucune longitude ne doit partir"
    assert_not_includes text, "Beauvechain", "le nom du projet n'a rien à faire dans la requête"
    assert_not_includes text, "Michael", "ni la légende, qui peut nommer quelqu'un"
    assert_not_includes text, @user.display_name.to_s, "ni le nom de la personne qui déclenche"

    assert_includes text, "Ribes nigrum", "la palette, elle, EST le vocabulaire demandé"
    assert_includes text, "##{@cassis.id}"
  end

  test "un seul tour, un seul outil, demandé par l'invite et non forcé" do
    body = avec_api([ reponse_outil({ "plants" => [] }) ]) { detecter }
    sent = body.first

    assert_equal 1, body.size, "un appel structuré ne boucle pas"
    assert_equal [ "report_plants" ], sent[:tools].map { |t| t[:name] }
    # Sonnet 5.5 refuse l'outil forcé (400) et `thinking: disabled` (400).
    assert_nil sent[:tool_choice], "tool_choice forcé = 400 sur Sonnet 5.5 : l'invite demande l'outil"
    assert_equal NovaBrain::MODEL, sent[:model]
    assert_nil sent[:output_config], "aucun effort envoyé : between_tools exige high ou moins, le défaut"
    assert_equal({ type: "between_tools" }, sent[:thinking], "le réglage le plus bas de Sonnet 5.5, pas disabled")
    guest = sent[:messages].first[:content].first[:text]
    assert_includes guest, "appelant l'outil report_plants"
  end

  test "l'image part en bloc borné, et l'aperçu est demandé avant la miniature" do
    client = ClientDeSonde.new
    body = avec_api([ reponse_outil({ "plants" => [] }) ], client: client) { detecter }
    blocks = body.first[:messages].first[:content]

    image = blocks.find { |b| b[:type] == "image" }
    assert image, "la photo doit vraiment partir"
    assert_equal "base64", image[:source][:type]
    assert_operator Base64.strict_decode64(image[:source][:data]).bytesize, :<=, NovaFiles::MAX_IMAGE_BYTES
    assert_equal [ :preview ], client.appels, "on demande l'APERÇU ; la miniature de grille est trop petite pour un modèle"
  end

  test "aucune écriture vers Immich : le journal du client ne contient que des lectures" do
    client = ClientDeSonde.new
    avec_api([ reponse_outil({ "plants" => [] }) ], client: client) { detecter }
    assert_equal %i[preview], client.appels.uniq.sort

    # Et le client lui-même n'a pas gagné de verbe d'écriture : le seul non-GET
    # de tout le fichier est la RECHERCHE `/api/search/metadata`, qui lit.
    source = File.read(Rails.root.join("app/lib/immich_client.rb"))
    verbs = source.scan(/Net::HTTP::(\w+)/).flatten.uniq.sort
    assert_equal %w[Get Post], verbs, "un Put/Patch/Delete ici serait une écriture dans Immich"
    post_paths = source.scan(/^\s*(?:body = )?post\("([^"]+)"/).flatten.uniq
    assert_equal [ "/api/search/metadata" ], post_paths, "le seul POST toléré est une recherche"
  end

  # ══ 3. Les échecs, typés ══════════════════════════════════════════════════

  test "529 puis 200 : le réessai de NovaBrain suffit, et la détection aboutit" do
    override = NovaBrain::ApiError.new(529, "overloaded")
    detection = nil
    body = avec_api([ override, reponse_outil({ "plants" => [] }) ]) { detection = detecter }

    assert_equal 2, body.size, "un 529 est passager : on rejoue une fois"
    assert detection.present?
    assert @scene.reload.album_detection_for("photo-1").present?
  end

  test "400 : exception typée, et RIEN n'est persisté" do
    error = assert_raises(PlantDetection::ModelUnavailable) do
      avec_api([ NovaBrain::ApiError.new(400, "bad request") ]) { detecter }
    end
    assert_includes error.message, "400"
    assert_empty @scene.reload.album_detections, "une détection ratée ne doit pas se lire demain comme « aucune plante »"
  end

  test "une réponse sans appel d'outil est un échec, pas une liste vide" do
    muted = { "stop_reason" => "end_turn", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
               "content" => [ { "type" => "text", "text" => "je ne sais pas" } ] }
    assert_raises(PlantDetection::ModelUnavailable) { avec_api([ muted ]) { detecter } }
    assert_empty @scene.reload.album_detections
  end

  test "sans clé API : échec typé et AUCUN appel réseau" do
    client = ClientDeSonde.new
    appele = false
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) do
      stub_singleton(NovaBrain, :api_key, -> { nil }) do
        stub_singleton(NovaBrain, :request, ->(*_a, **_k) { appele = true }) do
          assert_raises(PlantDetection::ModelUnavailable) { detecter }
        end
      end
    end
    assert_not appele, "pas de clé = pas de requête ; surtout pas un placeholder pris pour un résultat"
  end

  test "sans aperçu lisible, on ne demande rien au modèle" do
    client = ClientDeSonde.new(apercu: nil)
    appele = false
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) do
      stub_singleton(NovaBrain, :api_key, -> { "cle-de-test" }) do
        stub_singleton(NovaBrain, :request, ->(*_a, **_k) { appele = true }) do
          assert_raises(PlantDetection::PreviewUnavailable) { detecter }
        end
      end
    end
    assert_not appele, "payer un appel pour une photo qu'on n'a pas lue serait payer pour rien"
  end

  # ══ 4. On ne fait jamais confiance à la sortie brute ══════════════════════

  test "un identifiant de palette inventé est ÉCARTÉ, jamais suivi" do
    foreign = Project.create!(hub: @hub, name: "Autre chantier", kind: "design",
                               creator: @user, access: "all_access")
    elsewhere = Recording.compose!(bucket: foreign, creator: @user,
                                  recordable: PaletteItem.new(name: "Corylus avellana", strata: "shrub"),
                                  title: "Corylus avellana").recordable

    detection = nil
    avec_api([ reponse_outil({ "plants" => [
      { "latin_name" => "Corylus avellana", "confidence" => "high", "palette_item_ref" => elsewhere.id },
      { "latin_name" => "Rosa canina", "confidence" => "high", "palette_item_ref" => 999_999 }
    ] }) ]) { detection = detecter }

    assert_nil detection["plants"][0]["palette_item_id"], "un item d'un AUTRE chantier n'est pas la palette d'ici"
    assert_nil detection["plants"][1]["palette_item_id"]
  end

  test "confiance hors liste, bbox hors cadre, liste trop longue : tout est ramené dans ses bornes" do
    too = Array.new(PlantDetection::MAX_PLANTS + 5) do |i|
      { "latin_name" => "Espece #{i}", "confidence" => "absolue",
        "bbox" => { "x" => 0.9, "y" => 0.9, "w" => 1.7, "h" => -2 } }
    end

    detection = nil
    avec_api([ reponse_outil({ "plants" => too }) ]) { detection = detecter }

    assert_equal PlantDetection::MAX_PLANTS, detection["plants"].size
    assert_equal [ "low" ], detection["plants"].map { |p| p["confidence"] }.uniq,
                 "une confiance inconnue devient la plus basse, jamais la plus haute"
    box = detection["plants"].first["bbox"]
    assert_nil box, "une hauteur négative ne dessine rien : on préfère pas de boîte à une fausse boîte"
  end

  test "une boîte qui déborde du cadre est ROGNÉE, pas jetée — une plante coupée par le bord existe" do
    detection = nil
    avec_api([ reponse_outil({ "plants" => [
      { "latin_name" => "Ribes nigrum", "confidence" => "low",
        "bbox" => { "x" => 0.8, "y" => 0.7, "w" => 0.9, "h" => 0.8 } }
    ] }) ]) { detection = detecter }

    box = detection["plants"].first["bbox"]
    assert_in_delta 0.2, box["w"], 0.0001
    assert_in_delta 0.3, box["h"], 0.0001
  end

  test "une entrée sans aucun nom est écartée : elle ne dirait rien à personne" do
    detection = nil
    avec_api([ reponse_outil({ "plants" => [
      { "latin_name" => "", "common_name_fr" => "", "confidence" => "high" },
      { "latin_name" => "Ribes nigrum", "confidence" => "high" }
    ] }) ]) { detection = detecter }

    assert_equal 1, detection["plants"].size
  end

  test "le nom latin libre est raccroché au CATALOGUE quand l'espèce y est" do
    species = Plant::Species.create!(genus: Plant::Genus.create!(latin_name: "Corylus"),
                                    latin_name: "Corylus avellana")

    detection = nil
    avec_api([ reponse_outil({ "plants" => [
      { "latin_name" => "Corylus avellana 'Merveille de Bollwiller'", "confidence" => "medium" }
    ] }) ]) { detection = detecter }

    assert_equal species.id, detection["plants"].first["species_id"],
                 "le binôme fait foi : le cultivar n'a pas de fiche, l'espèce oui"
  end
end
