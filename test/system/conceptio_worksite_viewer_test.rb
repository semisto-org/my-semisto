require "application_system_test_case"

# ISC-926/927 (#1050) — LA VISIONNEUSE DES PHOTOS DE CHANTIER, DANS UN VRAI
# NAVIGATEUR.
#
# Deux choses ne se prouvent qu'ici, et une capture ne suffirait ni pour l'une ni
# pour l'autre :
#
#   ISC-927 — LE CENTRAGE SE MESURE. La visionneuse s'ouvre en `showModal()`, ce
#             qui devrait suffire (la feuille UA centre un `<dialog>` modal par
#             `margin: auto`) — mais le preflight Tailwind v4 pose `margin: 0`
#             sur TOUT, et la boîte se collait en haut à gauche. Un
#             `assert_selector` l'aurait vue « présente » dans les deux cas. On
#             compare donc le centre de la boîte au centre du viewport, en
#             1440 px ET en 390 px, où la variante large change de largeur.
#
#   ISC-926 — LE ··· S'OUVRE ET SES GESTES PARTENT. Le rendu du menu est tenu par
#             l'intégration ; ce qui ne s'y prouve pas, c'est qu'un humain peut
#             l'ouvrir et que « Détacher » lui demande confirmation AVANT d'agir.
class ConceptioWorksiteViewerTest < ApplicationSystemTestCase
  # 390 px : la largeur que l'ISC nomme. `MOBILE` du socle vaut 390 depuis #1215
  # — cette constante locale fait doublon et peut être retirée.
  MOBILE_390 = [ 390, 844 ].freeze

  # Le client de sonde : aucun banc n'a d'instance Immich. Il HÉRITE du vrai —
  # `album_web_url` et `web_url` restent ceux du produit.
  class ClientDeSonde < ImmichClient
    def initialize(media)
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = media
    end

    def configured? = true
    def albums = [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ]
    def album(id) = albums.find { |a| a[:id] == id }
    def album_media(_album_id) = [ @medias, false ]
    # Un VRAI PNG 1×1 : une fixture bricolée fait une image cassée, dont la
    # hauteur dépend du navigateur — et c'est la GÉOMÉTRIE qu'on mesure ici.
    def thumbnail(_asset_id)
      { body: Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="),
        content_type: "image/png" }
    end

    # Le navigateur VA chercher la source dès que `src` est posé : sans cette
    # sonde, le relais partirait vraiment vers `photos.test` et le banc
    # échouerait sur une résolution DNS. Les octets n'ont pas à être décodables —
    # ce qu'on éprouve, c'est la SURFACE et sa source, pas un codec.
    def video_chunk(_asset_id, range: nil)
      ImmichClient::VideoChunk.new(status: 206, body: "\x00\x00\x00\x18ftypmp42",
                                   content_type: "video/mp4", content_range: "bytes 0-23/24",
                                   total_bytes: 24)
    end
  end

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Terranova", kind: "design", creator: @user)
    @design.project_memberships.find_or_create_by!(user: @user)
    # PAS de `name:` : l'outil prend son titre FR canonique (« Conception »), et
    # les captures montrent alors le fil que Michael verra vraiment.
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
  end

  teardown do
    rendre_le_viewport_desktop!
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  # ── 390 px POUR DE VRAI ─────────────────────────────────────────────────────
  #
  # `resize_to(390, 844)` MENT sur ce poste : Chrome refuse de descendre sous
  # ~500 px de large, et `documentElement.clientWidth` répond 500. Une mesure
  # prise là prouverait le centrage à une largeur qu'on ne teste pas.
  #
  # On passe donc par l'émulation d'appareil, qui change le viewport de MISE EN
  # PAGE — `100vw`, `100dvh` et les media queries suivent.
  #
  # #1358 — ET PAR LE HELPER DU SOCLE, plus par un
  # `Emulation.setDeviceMetricsOverride` local. `emuler_viewport!` vérifie que
  # l'émulation a pris (#1215), pose l'échelle à 1 (le dézoom mobile de #1215),
  # garantit le `<meta name="viewport">` d'un fragment sans gabarit, et ATTEND
  # l'événement `resize` avant de rendre la main (#1347) — sans quoi la mesure
  # de centrage qui suit lirait une géométrie que Blink n'a pas encore
  # rafraîchie.
  def rendre_le_viewport_mobile!
    emuler_viewport!(MOBILE_390.first, MOBILE_390.last, dpr: 1, mobile: true)
  end

  def rendre_le_viewport_desktop!
    rendre_la_fenetre_au_desktop!
  rescue StandardError
    nil
  end

  def medias
    [ ImmichClient::Media.new(id: "asset-1", kind: "IMAGE", duration: nil, caption: "Le talus, mai",
                              taken_at: Time.zone.parse("2026-05-01 10:00"), latitude: 50.3281, longitude: 4.8801),
      ImmichClient::Media.new(id: "asset-2", kind: "VIDEO", duration: "00:00:12.500000", caption: nil,
                              taken_at: Time.zone.parse("2026-05-02 10:00"), latitude: 50.3282, longitude: 4.8802) ]
  end

  def avec_immich(&block)
    client = ClientDeSonde.new(medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }, &block)
  end

  # L'ORACLE DU CENTRAGE. On mesure contre `documentElement.clientWidth`, pas
  # contre `innerWidth` : un `position: fixed` se cale sur le viewport de mise en
  # page, qui EXCLUT la barre de défilement — comparer à `innerWidth` ferait
  # échouer un centrage parfait de la moitié d'une barre.
  def ecart_au_centre
    page.evaluate_script(<<~JS)
      (() => {
        const d = document.querySelector('[data-testid=worksite-viewer]')
        if (!d || !d.open) return null
        const r = d.getBoundingClientRect()
        const vw = document.documentElement.clientWidth
        const vh = document.documentElement.clientHeight
        return { dx: (r.left + r.width / 2) - (vw / 2),
                 dy: (r.top + r.height / 2) - (vh / 2),
                 w: Math.round(r.width), h: Math.round(r.height),
                 left: Math.round(r.left), top: Math.round(r.top), vw: vw, vh: vh }
      })()
    JS
  end

  # Le ··· , ouvert POUR DE VRAI. `js_click` porte (il hit-teste avant de
  # cliquer), mais un clic tiré juste après un `visit` peut arriver AVANT que
  # Stimulus n'ait connecté le contrôleur du menu : le geste part dans le vide et
  # l'échec se lit plus loin, sur une entrée « introuvable » — le motif que
  # `ouvrir_le_tiroir!` neutralise pour les `<details>`. On rejoue donc le clic
  # tant que le panneau n'est pas visible, et on ne le rejoue QUE dans ce cas
  # (un second clic sur un menu ouvert le refermerait).
  def ouvrir_le_menu!
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + ATTENTE_SERVEUR
    loop do
      exceeded = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) > limit }
      begin
        js_click "[data-testid=perma-toolbar] [data-testid=overflow-trigger]"
      rescue *VOLATILES => e
        # Le nœud trouvé a été remplacé entre le `find` et le clic — la barre
        # permanente est re-rendue à chaque visite, et le geste précédent en
        # déclenche une. Motif et liste d'erreurs de `cliquer_volatil!`.
        raise e if exceeded.call
        next
      end
      return if has_selector?("[data-testid=overflow-panel]", wait: 1)
      flunk("le ··· de la page ne s'ouvre pas") if exceeded.call
    end
  end

  def ouvrir_la_visionneuse!
    assert_selector "[data-testid=media-asset-1]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=media-asset-1]"
    assert_selector "[data-testid=worksite-viewer][open]", visible: :all, wait: ATTENTE_SERVEUR
  end

  def assert_centree(context)
    measure = ecart_au_centre
    assert measure, "#{context} : la visionneuse n'est pas ouverte"
    assert measure["w"].positive? && measure["h"].positive?,
           "#{context} : boîte de #{measure['w']}×#{measure['h']} — rien à centrer"
    detail = "boîte #{measure['w']}×#{measure['h']} posée en (#{measure['left']}, #{measure['top']}) " \
             "dans un viewport #{measure['vw']}×#{measure['vh']}"
    assert measure["dx"].abs <= 2,
           "#{context} : décalage horizontal de #{measure['dx'].round(1)} px — #{detail}"
    assert measure["dy"].abs <= 2,
           "#{context} : décalage vertical de #{measure['dy'].round(1)} px — #{detail}"
  end

  test "la visionneuse s'ouvre CENTRÉE en 1440 px et en 390 px" do
    avec_immich do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)
      ouvrir_la_visionneuse!
      # On vérifie le viewport réel avant de conclure : un `resize_to` qui n'a
      # pas pris rendrait la mesure vraie pour une largeur qu'on ne teste pas.
      assert_operator page.evaluate_script("document.documentElement.clientWidth"), :>=, 1200,
                      "le viewport desktop n'a pas pris — la mesure ne dirait rien de 1440 px"
      assert_centree "desktop"
      page.save_screenshot(Rails.root.join("tmp/screenshots/1050-visionneuse-desktop.png"))

      # 390 px : la variante large change de largeur (`calc(100vw - 1rem)`, puis
      # le plafond de la feuille UA), donc le centrage s'y rejoue — ce n'est pas
      # la même mesure.
      rendre_le_viewport_mobile!
      visit project_worksite_photos_path(@design)
      assert_equal MOBILE_390.first, page.evaluate_script("document.documentElement.clientWidth"),
                   "le viewport mobile n'a pas pris — la mesure ne dirait rien de 390 px"
      ouvrir_la_visionneuse!
      assert_centree "mobile 390"
      page.save_screenshot(Rails.root.join("tmp/screenshots/1050-visionneuse-mobile.png"))
    end
  end

  # ISC-928 — la surface vidéo n'est pas seulement PRÉSENTE dans le HTML : elle
  # prend la place de l'image quand le média est une vidéo, et l'inverse.
  test "un média vidéo montre le lecteur, une photo montre l'image" do
    avec_immich do
      sign_in_as @user
      visit project_worksite_photos_path(@design)
      ouvrir_la_visionneuse!

      state = ->(sel) { page.evaluate_script("getComputedStyle(document.querySelector('#{sel}')).display") }
      assert_equal "none", state.call("[data-testid=worksite-viewer] video"),
                   "sur une photo, le lecteur vidéo ne doit pas occuper la scène"

      js_click "[data-testid=viewer-next]"
      assert_selector "[data-testid=viewer-video]", visible: :all, wait: ATTENTE_SERVEUR
      assert_equal "none", state.call("[data-testid=worksite-viewer] img"),
                   "sur une vidéo, l'image fixe cède la place"
      source = page.evaluate_script("document.querySelector('[data-testid=viewer-video]').getAttribute('src')")
      assert_includes source.to_s, "/video/asset-2",
                      "le lecteur doit pointer le relais d'octets, sinon il s'ouvre vide"

      # ISC-929 — le lien de légende suit le média affiché, et vise l'ASSET.
      link = page.evaluate_script("document.querySelector('[data-testid=viewer-immich-link]').href")
      assert_equal "https://photos.test/photos/asset-2", link
    end
  end

  # ISC-926 — le ··· s'ouvre pour de vrai, et « Détacher » demande confirmation
  # AVANT d'agir : un détachement silencieux depuis un menu serait pire.
  test "le ··· de la page porte les gestes d'album, et le détachement se confirme" do
    avec_immich do
      sign_in_as @user
      visit project_worksite_photos_path(@design)

      @scene.update!(album: @scene.album.merge("synced_at" => 2.hours.ago.iso8601))
      visit project_worksite_photos_path(@design)

      ouvrir_le_menu!
      assert_selector "[data-testid=overflow-panel] [data-testid=refresh-album]", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=overflow-panel] [data-testid=detach-album]"
      page.save_screenshot(Rails.root.join("tmp/screenshots/1050-menu-album.png"))

      # « Ouvrir l'album dans Immich » : on vérifie sa CIBLE plutôt que de la
      # suivre — `photos.test` n'existe pas, et un `target=_blank` cliqué
      # laisserait un onglet mort derrière le banc.
      immich = page.evaluate_script("document.querySelector('[data-testid=overflow-panel] [data-testid=open-immich]').href")
      assert_equal "https://photos.test/albums/album-123", immich

      # « Rafraîchir », exercé DEPUIS le menu : il relit (il ne synchronise pas).
      #
      # L'ORACLE EST EN BASE, PAS À L'ÉCRAN. Attendre `[data-testid=album-name]`
      # ne prouvait rien : ce nœud est là AVANT le clic comme après, si bien que
      # l'attente passait instantanément et la lecture de la base tombait avant
      # que le PATCH n'ait atterri. Relevé sur ce banc même (« Expected
      # 23:26:33 to be > 01:25:41 ») — la famille d'échecs que #955/#956
      # documentent : l'oracle était déjà vrai avant l'action.
      js_click "[data-testid=overflow-panel] [data-testid=refresh-album]"
      attendre_en_base!("« Rafraîchir » depuis le menu n'a pas relu l'album") do
        @scene.reload.album_synced_at > 1.minute.ago
      end

      # « Détacher » : refuser ne détache RIEN. C'est ce que la confirmation
      # promet, et le seul moyen de prouver qu'elle est branchée.
      ouvrir_le_menu!
      dismiss_confirm { js_click "[data-testid=overflow-panel] [data-testid=detach-album]" }
      assert_equal "album-123", @scene.reload.album_id, "un refus doit laisser l'album en place"

      # On repart d'une page neuve : l'état du menu après un refus n'est pas ce
      # qu'on éprouve ici.
      visit project_worksite_photos_path(@design)
      ouvrir_le_menu!
      accept_confirm { js_click "[data-testid=overflow-panel] [data-testid=detach-album]" }
      assert_selector "[data-testid=album-select]", wait: ATTENTE_SERVEUR
      assert_nil @scene.reload.album_id, "accepter détache"
    end
  end
end
