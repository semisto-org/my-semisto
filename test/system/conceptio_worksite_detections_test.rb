require "application_system_test_case"

# ── #1327 (ISC-1396/1397) — LE GESTE, DANS UN VRAI NAVIGATEUR ───────────────
#
# Ce que l'intégration ne prouve pas et qui ne se prouve qu'ici :
#
#   · « la liste remplace le bloc SANS FERMER la visionneuse ni perdre la photo
#     courante » — un `turbo_stream` qui viserait mal, ou une modale qui se
#     referme sur la navigation, passe tous les bancs d'intégration ;
#   · « sa boîte dessinée sur la photo au survol » — le rectangle est posé par
#     du JavaScript à partir de `naturalWidth`/`naturalHeight`, donc il n'existe
#     que dans un navigateur qui a vraiment peint l'image ;
#   · le passage d'une photo à l'autre montre bien LA détection de chacune.
#
# AUCUN APPEL RÉEL AU MODÈLE : `NovaBrain.request` est bouché dans le processus
# du serveur (les bancs système partagent le processus), et Immich est un client
# de sonde. Le banc ne coûte rien et ne dépend d'aucun tiers.
class ConceptioWorksiteDetectionsTest < ApplicationSystemTestCase
  # Un VRAI PNG, et de 64×48 : c'est la GÉOMÉTRIE de la boîte qu'on mesure, et
  # un 1×1 étiré par `object-contain` rendrait le calcul indiscernable d'un
  # calcul faux.
  PNG_64x48 = Base64.decode64(
    "iVBORw0KGgoAAAANSUhEUgAAAEAAAAAwCAIAAAAuKetIAAAAtGVYSWZJSSoACAAAAAYAEgEDAAEA" \
    "AAABAAAAGgEFAAEAAABWAAAAGwEFAAEAAABeAAAAKAEDAAEAAAACAAAAEwIDAAEAAAABAAAAaYcE" \
    "AAEAAABmAAAAAAAAADhjAADoAwAAOGMAAOgDAAAGAACQBwAEAAAAMDIxMAGRBwAEAAAAAQIDAACg" \
    "BwAEAAAAMDEwMAGgAwABAAAA//8AAAKgBAABAAAAQAAAAAOgBAABAAAAMAAAAAAAAAAwuYKfAAAA" \
    "CXBIWXMAAAPoAAAD6AG1e1JrAAAAZElEQVRoge3PUQkAIBTAwBfMJOY0oCH8OITBAtzm7PV1wwUN" \
    "aEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhB" \
    "A1rQgBY8dgFrx3jiPCSy0QAAAABJRU5ErkJggg=="
  ).freeze

  class ClientDeSonde < ImmichClient
    def initialize(media)
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = media
    end

    def configured? = true
    def albums = [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ]
    def album(id) = albums.find { |a| a[:id] == id }
    def album_media(_album_id) = [ @medias, false ]
    def thumbnail(_asset_id) = { body: PNG_64x48, content_type: "image/png" }
    def preview(_asset_id) = { body: PNG_64x48, content_type: "image/png" }
  end

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Terranova", kind: "design", creator: @user)
    @design.project_memberships.find_or_create_by!(user: @user)
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    @cassis = Recording.compose!(
      bucket: @design, creator: @user, title: "Ribes nigrum",
      recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub")
    ).recordable
  end

  def medias
    [ ImmichClient::Media.new(id: "asset-1", kind: "IMAGE", duration: nil, caption: "Le talus, mai",
                              taken_at: Time.zone.parse("2026-05-01 10:00"),
                              latitude: 50.3281, longitude: 4.8801),
      ImmichClient::Media.new(id: "asset-2", kind: "IMAGE", duration: nil, caption: "La haie, mai",
                              taken_at: Time.zone.parse("2026-05-02 10:00"),
                              latitude: 50.3282, longitude: 4.8802) ]
  end

  def reponse_outil(plants)
    { "stop_reason" => "tool_use", "usage" => { "input_tokens" => 2_400, "output_tokens" => 250 },
      "content" => [ { "type" => "tool_use", "id" => "tu_1", "name" => "report_plants",
                       "input" => { "plants" => plants } } ] }
  end

  def avec_immich_et_nova(plants, &block)
    client = ClientDeSonde.new(medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) do
      stub_singleton(NovaBrain, :api_key, -> { "cle-de-banc" }) do
        stub_singleton(NovaBrain, :request, ->(_k, _b, **_kw) { reponse_outil(plants) }, &block)
      end
    end
  end

  def cassis_vu
    [ { "latin_name" => "Ribes nigrum", "common_name_fr" => "Cassissier", "confidence" => "high",
        "palette_item_ref" => @cassis.id, "bbox" => { "x" => 0.15, "y" => 0.2, "w" => 0.4, "h" => 0.5 },
        "note" => "feuilles palmées, port buissonnant" },
      { "latin_name" => "Urtica dioica", "common_name_fr" => "Ortie", "confidence" => "low",
        "palette_item_ref" => nil, "bbox" => { "x" => 0.65, "y" => 0.55, "w" => 0.25, "h" => 0.3 } } ]
  end

  # Le clic est REJOUÉ tant que la boîte ne s'ouvre pas — même motif que
  # `ouvrir_le_menu!` du banc voisin. Après un placement, la page revient avec
  # son bandeau de confirmation, qui décale la liste ENTRE le test de survol de
  # `js_click` et le clic lui-même : le geste tombait alors sur le bloc de
  # dessous. On ne rejoue que tant que rien ne s'est ouvert (un second clic sur
  # une vignette déjà ouverte serait sans effet, mais autant ne pas le tirer).
  def ouvrir_la_visionneuse!(asset = "asset-1")
    assert_selector "[data-testid=media-#{asset}]", wait: ATTENTE_SERVEUR
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + ATTENTE_SERVEUR
    loop do
      begin
        js_click "[data-testid=media-#{asset}]"
      rescue StandardError, Minitest::Assertion => e
        raise e if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limit
      end
      return if has_selector?("[data-testid=worksite-viewer][open]", visible: :all, wait: 1)
      flunk("la visionneuse ne s'ouvre pas sur #{asset}") if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limit
    end
  end

  # La boîte de détection telle que le navigateur l'a POSÉE, et le cadre que
  # `object-contain` a réellement peint. L'oracle compare les deux : une boîte
  # posée en pourcentages du conteneur (le défaut qu'on évite) tomberait hors du
  # cadre peint dès que la photo n'a pas le rapport de sa boîte.
  def mesure_de_la_boite
    page.evaluate_script(<<~JS)
      (() => {
        const box = document.querySelector('[data-testid=viewer-detection-box]')
        const img = document.querySelector('[data-worksite-viewer-target=image]')
        if (!box || box.hidden || !img) return null
        const b = box.getBoundingClientRect()
        const i = img.getBoundingClientRect()
        const echelle = Math.min(i.width / img.naturalWidth, i.height / img.naturalHeight)
        const pw = img.naturalWidth * echelle, ph = img.naturalHeight * echelle
        const peint = { left: i.left + (i.width - pw) / 2, top: i.top + (i.height - ph) / 2, w: pw, h: ph }
        return { fx: (b.left - peint.left) / peint.w, fy: (b.top - peint.top) / peint.h,
                 fw: b.width / peint.w, fh: b.height / peint.h, pw: Math.round(pw), ph: Math.round(ph) }
      })()
    JS
  end

  test "détecter depuis la visionneuse : la liste arrive sans fermer la boîte, et la boîte se dessine au survol" do
    avec_immich_et_nova(cassis_vu) do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)
      ouvrir_la_visionneuse!

      # Avant : la photo n'a jamais été analysée, et l'écran le dit.
      assert_selector "[data-testid=detection-none-yet-asset-1]", wait: ATTENTE_SERVEUR
      assert_equal "Détecter les espèces", find("[data-testid=viewer-detect]").value

      js_click "[data-testid=viewer-detect]"

      # APRÈS : la liste est là, ET la visionneuse est toujours ouverte sur la
      # MÊME photo. C'est la moitié de l'ISC que seul un navigateur prouve.
      assert_selector "[data-testid=viewer-detections-asset-1] [data-testid=detection-row-0]",
                      wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=worksite-viewer][open]", visible: :all
      assert_selector "[data-testid=viewer-caption]", text: "Le talus, mai"
      # Le bouton dit maintenant « Relancer » : la photo EST analysée, et le
      # geste offert n'est plus le même.
      assert_equal "Relancer la détection", find("[data-testid=viewer-detect]").value
      assert_selector "[data-testid=detection-confidence-0]", text: "sûre"
      assert_selector "[data-testid=detection-confidence-1]", text: "incertaine"
      assert_selector "[data-testid=detection-unmatched-1]", text: /pas dans la palette/

      # ── LA BOÎTE, AU SURVOL ───────────────────────────────────────────────
      assert_no_selector "[data-testid=viewer-detection-box]:not([hidden])"
      find("[data-testid=viewer-detections-asset-1] [data-testid=detection-row-0]").hover
      assert_selector "[data-testid=viewer-detection-box]:not([hidden])", wait: ATTENTE_SERVEUR

      measure = mesure_de_la_boite
      assert measure, "la boîte n'a pas été posée"
      assert_in_delta 0.15, measure["fx"], 0.02, "la boîte se cale sur l'image PEINTE, pas sur son conteneur"
      assert_in_delta 0.20, measure["fy"], 0.02
      assert_in_delta 0.40, measure["fw"], 0.02
      assert_in_delta 0.50, measure["fh"], 0.02

      # La capture de la PR : le geste et son résultat, boîte comprise.
      page.save_screenshot(Rails.root.join("tmp/detection-visionneuse.png").to_s)

      # ── LA PHOTO SUIVANTE MONTRE SA PROPRE DÉTECTION (ici : aucune) ───────
      js_click "[data-testid=viewer-next]"
      assert_selector "[data-testid=detection-none-yet-asset-2]", wait: ATTENTE_SERVEUR
      assert_equal "Détecter les espèces", find("[data-testid=viewer-detect]").value,
                   "le libellé suit la photo, pas la dernière action"
      assert_no_selector "[data-testid=viewer-detections-asset-1] [data-testid=detection-row-0]", visible: true
      # Changer de photo efface la boîte de la précédente : sinon un rectangle
      # resterait posé sur une image qui n'est plus la sienne.
      assert_no_selector "[data-testid=viewer-detection-box]:not([hidden])"
    end
  end

  test "placer sur le plan depuis la visionneuse : le plant apparaît, et le bouton devient un lien" do
    avec_immich_et_nova(cassis_vu) do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)
      ouvrir_la_visionneuse!
      js_click "[data-testid=viewer-detect]"
      assert_selector "[data-testid=viewer-detections-asset-1] [data-testid=detection-place-0]",
                      wait: ATTENTE_SERVEUR

      assert_difference -> { PlantMarker.count }, 1 do
        js_click "[data-testid=viewer-detections-asset-1] [data-testid=detection-place-0]"
        attendre_en_base!("le plant n'a pas été posé") { PlantMarker.exists? }
      end

      # ON ATTEND LA PAGE REVENUE, et pas seulement l'écriture en base. Sans ce
      # point d'ancrage, la vignette de l'ANCIENNE page est encore cliquable :
      # la visionneuse s'y ouvre, puis la navigation la remplace, et l'assertion
      # suivante cherche dans une boîte fermée. Mesuré, pas supposé.
      assert_text "posé sur le plan", wait: ATTENTE_SERVEUR

      # Le retour se fait sur la page des photos, et la proposition PLACÉE ne
      # propose plus de l'être : elle mène au plan.
      ouvrir_la_visionneuse!
      assert_selector "[data-testid=viewer-detections-asset-1] [data-testid=detection-placed-0]",
                      text: /n° 1/, wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=viewer-detections-asset-1] [data-testid=detection-place-0]"

      page.save_screenshot(Rails.root.join("tmp/detection-placee.png").to_s)

      link = find("[data-testid=viewer-detections-asset-1] [data-testid=detection-placed-0]")
      assert_includes link[:href].to_s, project_conception_editor_path(@design)
    end
  end
end
