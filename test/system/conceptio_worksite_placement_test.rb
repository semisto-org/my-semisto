require "application_system_test_case"

# ISC-930 (#1051, phase 1) — LE DÉPÔT D'UNE PHOTO SUR LE PLAN, DANS UN VRAI
# NAVIGATEUR.
#
# Ce qui ne se prouve QUE ici : le geste. L'intégration tient déjà le tiroir, la
# persistance, la relecture et la distinction — mais elle poste un formulaire
# que personne n'a rempli à la main. Or entre « le serveur sait écrire une
# position » et « on peut en poser une », il y a un pointeur, un `<svg>` fluide
# dont la largeur à l'écran n'a rien à voir avec ses 1600 unités, et une
# conversion en fractions qui doit tomber juste.
#
# DEUX CHEMINS, DEUX BANCS, parce que ce sont deux gestes :
#   · le GLISSER, à 1440 px — presser la vignette, traîner, lâcher sur le plan ;
#   · le PORTER-PUIS-POSER, à 390 px, AU DOIGT — le seul jouable d'une main.
#
# L'ORACLE EST EN BASE, jamais à l'écran : on mesure la position écrite sur la
# scène, pas la présence d'un nœud qui pourrait être là avant comme après. Et on
# lâche À CÔTÉ du centre : un oracle qui vise le milieu passerait pour un
# contrôleur qui ignore le pointeur et pose tout au centre.
#
# UN PIÈGE MESURÉ ICI, qui vaut pour tout banc de geste sur cette page : un clic
# tiré juste après un `visit` peut arriver AVANT que Stimulus n'ait connecté le
# contrôleur. Le geste part alors dans le vide et l'échec se lit bien plus loin
# — « le plan ne dépose rien » — au lieu de « la prise n'a pas eu lieu ». Le
# contrôleur pose donc un témoin de branchement (`data-worksite-placement-ready`)
# et le banc l'attend, plutôt que de rejouer des clics en espérant.
class ConceptioWorksitePlacementTest < ApplicationSystemTestCase
  MOBILE_390 = [ 390, 844 ].freeze

  class ClientDeSonde < ImmichClient
    def initialize(medias)
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = medias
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

    @design = Project.create!(hub: @hub, name: "Terranova", kind: "design", creator: @user)
    @design.project_memberships.find_or_create_by!(user: @user)
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
  end

  teardown do
    rendre_le_viewport_desktop!
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  def medias
    [ ImmichClient::Media.new(id: "asset-gps", kind: "IMAGE", duration: nil, caption: "Le talus, mai",
                              taken_at: Time.zone.parse("2026-05-01 10:00"),
                              latitude: 50.3281, longitude: 4.8801),
      ImmichClient::Media.new(id: "asset-sans", kind: "IMAGE", duration: nil, caption: "Scan du relevé",
                              taken_at: Time.zone.parse("2026-05-02 10:00"), latitude: nil, longitude: nil) ]
  end

  def avec_immich(&block)
    client = ClientDeSonde.new(medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }, &block)
  end

  # 390 px POUR DE VRAI : `resize_to` ment (Chrome refuse de descendre sous
  # ~500 px). L'émulation d'appareil change le viewport de MISE EN PAGE — et on
  # le vérifie avant de mesurer quoi que ce soit.
  #
  # #1358 — la pose est celle du socle (`emuler_viewport!`), qui ATTEND en plus
  # l'événement `resize` (#1347). Ça compte ici plus qu'ailleurs : le geste
  # tactile se joue en coordonnées de VIEWPORT, et toucher le plan pendant que
  # Blink applique encore la nouvelle taille, c'est viser une géométrie périmée.
  def rendre_le_viewport_mobile!
    emuler_viewport!(MOBILE_390.first, MOBILE_390.last, dpr: 1, mobile: true)
    # Le viewport ne fait pas le doigt : l'émulation tactile est un réglage
    # SÉPARÉ. Sans elle, un « tap » n'existe pas et le banc ne prouverait le
    # geste qu'à la souris — à 390 px, ce n'est pas le geste qu'on livre.
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled",
                                    enabled: true, maxTouchPoints: 1)
  end

  def rendre_le_viewport_desktop!
    rendre_la_fenetre_au_desktop!
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
  rescue StandardError
    nil
  end

  # UN VRAI DOIGT, pas un clic. `Input.dispatchTouchEvent` fait naître dans la
  # page la séquence complète — `touchstart`, `pointerdown` de type `touch`,
  # puis `touchend` — celle qu'un pouce produit sur le téléphone de Michael.
  # C'est le seul geste qui prouve le chemin tactile ; une souris à 390 px de
  # large prouverait une souris.
  #
  # #1350 — LE REPÉRAGE PASSE SOUS LA REPRISE, le doigt reste dehors. Le
  # défilement et la lecture de la boîte sont deux instructions sans EFFET : les
  # rejouer ensemble ne peut rien envoyer deux fois. Le toucher lui-même part
  # APRÈS, une seule fois, en coordonnées d'écran — il ne tient plus de nœud.
  def toucher!(selector)
    point = sur_le_noeud_vivant!("point de toucher de #{selector}") do
      element = find(selector)
      page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", element)
      page.evaluate_script(<<~JS, element)
        ((node) => { const r = node.getBoundingClientRect()
                     return { x: r.left + r.width / 2, y: r.top + r.height / 2 } })(arguments[0])
      JS
    end
    navigateur = page.driver.browser
    navigateur.execute_cdp("Input.dispatchTouchEvent", type: "touchStart",
                           touchPoints: [ { x: point["x"], y: point["y"] } ])
    navigateur.execute_cdp("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])
  end

  def plan = find("[data-testid=worksite-plan]")

  # La boîte du plan À L'ÉCRAN : le `viewBox` fait 1600×900 et n'a rien à voir
  # avec sa largeur rendue. C'est cette boîte-là qui convertit un pixel de
  # pointeur en fraction de scène, donc c'est elle que l'oracle doit lire.
  def boite_du_plan
    page.evaluate_script(<<~JS)
      (() => { const r = document.querySelector('[data-testid=worksite-plan]').getBoundingClientRect()
               return { w: r.width, h: r.height } })()
    JS
  end

  test "on GLISSE une photo sans position sur le plan, et elle y reste" do
    avec_immich do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)

      # Le titre est rendu en `uppercase` par la feuille : Capybara compare le
      # texte AFFICHÉ, pas la source. On compare donc sans la casse plutôt que
      # de recopier la mise en forme dans l'attente.
      assert_selector "[data-testid=unplaced-title]",
                      text: /#{Regexp.escape(I18n.t('conceptio.worksite.unplaced_title', count: 1))}/i,
                      wait: ATTENTE_SERVEUR
      assert_selector "[data-worksite-placement-ready]", visible: :all, wait: ATTENTE_SERVEUR
      # #1350 — le défilement refait sa capture sous la reprise ; les deux nœuds
      # que le glissé Selenium utilise ensuite sont pris APRÈS, donc frais.
      sur_le_noeud_vivant!("plan du chantier, avant le glissé") do
        page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", plan)
      end
      vignette = find("[data-testid=place-asset-sans]")
      cible = plan
      boite = boite_du_plan

      # Un glissement JOUÉ : pression sur la vignette, déplacement en plusieurs
      # temps (une seule étape ne produirait pas de `pointermove` intermédiaire,
      # donc jamais le franchissement du seuil), lâcher sur le plan — À CÔTÉ du
      # centre, pour que l'oracle éprouve l'ENDROIT du lâcher et pas seulement
      # qu'une position s'écrit.
      dx = -160
      dy = 60
      page.driver.browser.action
          .move_to(vignette.native).click_and_hold
          .move_to(cible.native, 0, 0)
          .move_by(dx, dy)
          .release.perform

      position = attendre_en_base!("le glissement n'a écrit aucune position") do
        @scene.reload.album_position_for("asset-sans")
      end
      assert_in_delta 0.5 + (dx / boite["w"]), position["x"].to_f, 0.03,
                      "la fraction en X ne suit pas l'endroit du lâcher"
      assert_in_delta 0.5 + (dy / boite["h"]), position["y"].to_f, 0.03,
                      "la fraction en Y ne suit pas l'endroit du lâcher"

      # Et l'écran revient avec l'épingle : le losange, pas le disque.
      assert_selector "[data-testid=pin-asset-sans] polygon", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=pin-asset-gps] circle"
      assert_selector "[data-testid=pin-legend]"
      page.save_screenshot(Rails.root.join("tmp/screenshots/1051-placement-desktop.png"))
    end
  end

  test "à 390 px, on PREND la photo puis on TOUCHE le plan" do
    avec_immich do
      sign_in_as @user
      rendre_le_viewport_mobile!
      visit project_worksite_photos_path(@design)
      assert_equal MOBILE_390.first, page.evaluate_script("document.documentElement.clientWidth"),
                   "le viewport mobile n'a pas pris — la mesure ne dirait rien de 390 px"

      assert_selector "[data-testid=place-asset-sans]", wait: ATTENTE_SERVEUR
      assert_selector "[data-worksite-placement-ready]", visible: :all, wait: ATTENTE_SERVEUR

      # LA PRISE, AU DOIGT. Le bandeau dit qu'on porte une photo — un mode dans
      # lequel on entre sans le savoir est un piège — et il est l'oracle du tap.
      toucher! "[data-testid=place-asset-sans]"
      assert_selector "[data-testid=placement-banner]",
                      text: /#{Regexp.escape('Scan du relevé')}/, wait: ATTENTE_SERVEUR
      page.save_screenshot(Rails.root.join("tmp/screenshots/1051-placement-mobile.png"))

      # LE DÉPÔT, AU DOIGT AUSSI, et pas n'importe où : à un quart du bord
      # gauche du plan. On éprouve que l'ENDROIT compte, pas seulement qu'une
      # position s'écrit.
      # #1350 — la capture vit sous la reprise ; la lecture qui suit ne tient plus
      # de nœud (elle repart du sélecteur), et le doigt part en coordonnées.
      sur_le_noeud_vivant!("plan du chantier, avant le dépôt au doigt") do
        page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", plan)
      end
      coin = page.evaluate_script(<<~JS)
        (() => { const r = document.querySelector('[data-testid=worksite-plan]').getBoundingClientRect()
                 return { x: r.left + r.width / 4, y: r.top + r.height / 2 } })()
      JS
      page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: "touchStart",
                                      touchPoints: [ { x: coin["x"], y: coin["y"] } ])
      page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])

      position = attendre_en_base!("le dépôt au doigt n'a écrit aucune position") do
        @scene.reload.album_position_for("asset-sans")
      end
      assert_in_delta 0.25, position["x"].to_f, 0.03, "le dépôt doit tomber là où le doigt s'est posé"
      assert_in_delta 0.5, position["y"].to_f, 0.03
      assert_selector "[data-testid=pin-asset-sans] polygon", wait: ATTENTE_SERVEUR
    end
  end

  test "une position posée se retire depuis la liste, et la photo revient dans le tiroir" do
    @scene.place_media!(asset_id: "asset-sans", x: 0.3, y: 0.4)
    avec_immich do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)

      assert_selector "[data-testid=pin-asset-sans] polygon", wait: ATTENTE_SERVEUR
      js_click "[data-testid=unplace-asset-sans]"

      attendre_en_base!("le retrait n'a rien effacé") { @scene.reload.album_position_for("asset-sans").nil? }
      assert_selector "[data-testid=place-asset-sans]", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=pin-asset-sans]"
    end
  end
end
