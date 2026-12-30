require "application_system_test_case"

# ISC-931 (#1051, phase 2) — LE RATTACHEMENT, DANS UN VRAI NAVIGATEUR.
#
# Ce que l'intégration ne peut PAS prouver, et qui est pourtant tout le risque
# de cette phase : la visionneuse porte UNE liste par photo, toutes rendues par
# le serveur et cachées, plus UN seul formulaire d'ajout partagé. C'est
# `worksite_viewer#paintLinks` qui décide laquelle se montre et quel identifiant
# part avec le formulaire. Si ce câblage se trompe d'un cran, l'écran nomme les
# rattachements de la photo VOISINE et le geste rattache la MAUVAISE image — sans
# qu'aucune requête n'échoue, donc sans qu'aucun test d'intégration ne bronche.
#
# L'oracle est donc double, et les deux comptent : ce que l'écran MONTRE, et ce
# que la base ENREGISTRE (`asset_id`, celui de la photo réellement ouverte).
#
# Le banc produit aussi les deux captures de la DoD — 1440 et 390 — sur le geste
# livré. À 390 px, le viewport passe par l'émulation CDP et se VÉRIFIE :
# `resize_to` ment sous ~500 px (Chrome refuse de descendre et recadre en
# silence, cf. #1215), et une capture qui ment ne prouve rien.
class ConceptioWorksiteLinksTest < ApplicationSystemTestCase
  MOBILE_390 = [ 390, 844 ].freeze

  class ClientDeSonde < ImmichClient
    def initialize(media)
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = media
    end

    def configured? = true
    def albums = [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ]
    def album(id) = albums.find { |a| a[:id] == id }
    def album_media(_album_id) = [ @medias, false ]

    # Un VRAI PNG 1×1 : une vignette bricolée rendrait une image cassée, dont la
    # géométrie dépend du navigateur.
    def thumbnail(_asset_id)
      { body: Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="),
        content_type: "image/png" }
    end
  end

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt du Tilleul", kind: "design", creator: @user)
    @design.project_memberships.find_or_create_by!(user: @user)
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    @pommier = Recording.compose!(
      bucket: @design, creator: @user, parent: @concept,
      recordable: PlantMarker.new(x: 0.35, y: 0.45, number: 1, species_name: "Malus domestica 'Reinette étoilée'"),
      title: "Malus domestica 'Reinette étoilée'"
    )
    @mare = Recording.compose!(
      bucket: @design, creator: @user, parent: @concept,
      recordable: CanvasFeature.new(kind: "water", name: "Mare du bas",
                                    geometry: { "points" => [ [ 0.6, 0.6 ], [ 0.75, 0.6 ], [ 0.7, 0.75 ] ] }),
      title: "Mare du bas"
    )
  end

  teardown do
    rendre_le_viewport_desktop!
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  # Deux photos géolocalisées : il en FAUT deux, sinon « la visionneuse montre la
  # liste de la bonne photo » serait vrai par accident.
  def medias
    [ ImmichClient::Media.new(id: "asset-un", kind: "IMAGE", duration: nil, caption: "Le talus, mai",
                              taken_at: Time.zone.parse("2026-05-01 10:00"),
                              latitude: 50.3281, longitude: 4.8801),
      ImmichClient::Media.new(id: "asset-deux", kind: "IMAGE", duration: nil, caption: "La mare, juin",
                              taken_at: Time.zone.parse("2026-06-02 10:00"),
                              latitude: 50.3283, longitude: 4.8804) ]
  end

  def avec_immich(&block)
    client = ClientDeSonde.new(medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }, &block)
  end

  # 390 px POUR DE VRAI. `resize_to` ment (Chrome refuse de descendre sous
  # ~500 px et recadre sans le dire — #1215) : l'émulation d'appareil change le
  # viewport de MISE EN PAGE, et le banc REFUSE de continuer si la page ne
  # confirme pas 390. Une capture prise à 500 px et légendée « mobile » est pire
  # que pas de capture du tout.
  #
  # #1358 — c'est `emuler_viewport!` qui porte ce refus désormais, et il le
  # porte mieux : son oracle est `documentElement.clientWidth` (le viewport de
  # MISE EN PAGE) et non `window.innerWidth` (le viewport VISUEL, qui suit le
  # dézoom et retarde d'un `resize` — #1215/#1347), et il ne le lit qu'APRÈS
  # l'événement `resize`.
  def rendre_le_viewport_mobile!
    emuler_viewport!(MOBILE_390.first, MOBILE_390.last, dpr: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 1)
  end

  def rendre_le_viewport_desktop!
    rendre_la_fenetre_au_desktop!
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
  rescue StandardError
    nil
  end

  def capture!(name)
    path = Rails.root.join("tmp/screenshots/#{name}.png")
    FileUtils.mkdir_p(path.dirname)
    page.save_screenshot(path)
    path
  end

  # On ouvre par la LIGNE D'ALBUM et non par l'épingle du plan. Mesuré ici, et
  # ça vaut d'être écrit : `js_click` finit par `arguments[0].click()`, et un
  # nœud SVG (`<g>`) n'a pas cette méthode en Chrome — l'épingle lève
  # « arguments[0].click is not a function ». La ligne d'album est un élément
  # HTML, câblée sur le MÊME `worksite-viewer#open` que l'épingle : c'est le même
  # chemin de code, joué par la porte qui se clique. (Même choix que le banc
  # `conceptio_worksite_viewer_test` de la phase 1.)
  def ouvrir_la_visionneuse!(asset_id)
    assert_selector "[data-testid=media-#{asset_id}]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=media-#{asset_id}]"
    assert_selector "[data-testid=worksite-viewer][open]", visible: :all, wait: ATTENTE_SERVEUR
  end

  # « Ce que montre cette photo » DOIT tomber dans la boîte visible de la modale,
  # sans défiler. La boîte est bornée (`.tn-modal--wide`, 85dvh) et elle défile :
  # un bloc qui déborde reste donc PRÉSENT, cliquable pour Capybara, et invisible
  # pour un humain — exactement le défaut mesuré au premier passage de ce banc,
  # que seule une capture a montré. L'assertion le rend impossible à refaire en
  # silence : on compare les DEUX bas, celui du bloc et celui de la modale.
  def assert_bloc_des_liens_dans_le_pli!
    overflowed = page.evaluate_script(<<~JS)
      (() => {
        const boite = document.querySelector('[data-testid=worksite-viewer]').getBoundingClientRect()
        const bloc = document.querySelector('[data-testid=viewer-links]').getBoundingClientRect()
        return Math.round(bloc.bottom - boite.bottom)
      })()
    JS
    assert overflowed <= 0,
           "« Ce que montre cette photo » dépasse de #{overflowed} px sous le pli de la modale — " \
           "le geste existe mais personne ne le voit"
  end

  test "depuis la visionneuse, on rattache la photo OUVERTE à ce qu'elle montre" do
    avec_immich do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)

      # On ouvre la SECONDE photo : c'est le seul moyen d'éprouver que le
      # contrôleur suit la photo courante et ne retombe pas sur la première.
      ouvrir_la_visionneuse!("asset-deux")
      assert_selector "[data-testid=viewer-caption]", text: "La mare, juin", wait: ATTENTE_SERVEUR

      # La liste montrée est CELLE DE LA PHOTO OUVERTE, et aucune autre.
      assert_selector "[data-testid=viewer-links-asset-deux]", visible: true, wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=viewer-links-asset-un]", visible: true
      assert_selector "[data-testid=viewer-links-empty-asset-deux]", visible: true
      assert_bloc_des_liens_dans_le_pli!

      # Le geste livré : on désigne ce que la photo montre, on rattache.
      select "Mare du bas", from: "worksite-link-subject"
      capture! "1051-p2-viewer-desktop-1440-avant"

      # L'oracle du CÂBLAGE, avant même de soumettre : le champ caché du
      # formulaire partagé porte l'identifiant de la photo OUVERTE. C'est
      # exactement ce que `paintLinks` a pour seul travail, et c'est ce qui
      # casserait en silence si la visionneuse se décalait d'un cran.
      assert_equal "asset-deux",
                   page.evaluate_script("document.querySelector('[data-testid=viewer-link-form] input[name=asset_id]').value")

      # `js_click` et non `.click` : motif #1073, le clic Selenium est parfois
      # avalé — mesuré sur CE bouton (le premier passage a rendu une capture où
      # la modale était intacte, sélection faite, et rien n'était parti).
      js_click "[data-testid=viewer-link-submit]"

      # L'ORACLE EST EN BASE, et il porte l'identifiant de la photo OUVERTE.
      link = attendre_en_base!("le rattachement n'a pas atterri") do
        WorksitePhotoLink.find_by(subject_recording_id: @mare.id)
      end
      assert_equal "asset-deux", link.asset_id,
                   "le formulaire a rattaché une autre photo que celle qu'on regardait"

      # Et l'écran revient en le NOMMANT, sur la bonne photo. On repart d'une
      # page NEUVE : après la soumission, Turbo peint d'abord son instantané en
      # cache — c'est-à-dire la page telle qu'elle était, visionneuse OUVERTE —
      # et un hit-test tiré pendant cet aperçu tombe sur l'image de la modale
      # (mesuré : « [data-testid=media-asset-deux] est recouvert par <img> »).
      visit project_worksite_photos_path(@design)
      assert_no_selector "[data-testid=worksite-viewer][open]", visible: :all, wait: ATTENTE_SERVEUR
      ouvrir_la_visionneuse!("asset-deux")
      assert_selector "[data-testid=viewer-links-asset-deux]", text: /Mare du bas/, wait: ATTENTE_SERVEUR
      assert_bloc_des_liens_dans_le_pli!
      capture! "1051-p2-viewer-desktop-1440"

      # L'AUTRE BORD, dans la foulée : la fiche de l'élément montre sa photo.
      # Le panneau s'ouvre par l'URL de l'éditeur, comme après une pose.
      visit project_conception_editor_path(@design, feature: @mare.id)
      assert_selector "[data-testid=subject-photos]", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=subject-photo-#{link.recording.id}]", wait: ATTENTE_SERVEUR
      capture! "1051-p2-autre-bord-desktop-1440"
    end
  end

  test "à 390 px, la visionneuse nomme ce que la photo montre et le geste reste atteignable" do
    WorksitePhotoLink.create!(asset_id: "asset-un", subject_recording: @pommier).then do |link|
      Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                         recordable: link, title: link.recording_title)
    end

    avec_immich do
      sign_in_as @user
      visit project_worksite_photos_path(@design)
      rendre_le_viewport_mobile!
      visit project_worksite_photos_path(@design)
      assert_equal MOBILE_390.first, page.evaluate_script("window.innerWidth"),
                   "la page ne confirme pas 390 px — la capture ne prouverait rien"

      ouvrir_la_visionneuse!("asset-un")
      assert_selector "[data-testid=viewer-links-asset-un]",
                      text: /Reinette étoilée/, wait: ATTENTE_SERVEUR
      # Le geste ne doit pas se replier hors de l'écran à 390 px : le sélecteur
      # et son bouton restent VISIBLES, pas seulement présents.
      assert_selector "[data-testid=viewer-link-subject]", visible: true
      assert_selector "[data-testid=viewer-link-submit]", visible: true
      assert_bloc_des_liens_dans_le_pli!
      capture! "1051-p2-viewer-mobile-390"
    end
  end
end
