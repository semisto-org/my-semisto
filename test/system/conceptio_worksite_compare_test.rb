require "application_system_test_case"

# ISC-932 (#1051, phase 3) — LE GLISSEMENT AVANT / APRÈS, DANS UN VRAI
# NAVIGATEUR.
#
# Ce qui ne se prouve QUE ici : le geste. L'intégration tient déjà le
# regroupement, le couple choisi, l'absence de geste sur une seule date et le
# fait que l'URL rouvre la comparaison — mais elle lit du HTML, et un curseur
# rendu n'est pas un curseur qui bouge.
#
# L'ORACLE EST L'ÉTAT RÉSULTANT, jamais le geste : on lâche la poignée à un
# endroit précis du cadre, puis on relit `data-worksite-compare-position` ET la
# césure réellement posée sur l'image (`style.clipPath`). Un banc qui vérifierait
# « le pointeur a bougé » passerait sur une césure immobile — c'est exactement le
# défaut qu'on craint.
#
# ET ON LÂCHE À CÔTÉ DU MILIEU. Un oracle qui viserait 50 % passerait sur un
# contrôleur qui ignore le pointeur et remet tout au centre.
class ConceptioWorksiteCompareTest < ApplicationSystemTestCase
  MOBILE_390 = [ 390, 844 ].freeze
  CASE_CENTRE = "6.4".freeze

  class ClientDeSonde < ImmichClient
    def initialize(medias)
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = medias
    end

    def configured? = true
    def albums = [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ]
    def album(id) = albums.find { |a| a[:id] == id }
    def album_media(_album_id) = [ @medias, false ]

    # DEUX APLATS DISTINCTS, et c'est indispensable ici : une comparaison de deux
    # images identiques rendrait une capture sur laquelle personne ne peut voir
    # si la césure a bougé. L'« avant » est sombre, l'« après » est clair — la
    # ligne de partage se lit à l'œil sur la capture jointe à la PR.
    def thumbnail(asset_id)
      sombre = !asset_id.to_s.include?("septembre")
      { body: self.class.png_uni(*(sombre ? [ 58, 48, 38 ] : [ 214, 226, 196 ])),
        content_type: "image/png" }
    end

    # Un PNG VALIDE fabriqué ici plutôt que collé en base64 : un blob opaque de
    # trois lignes ne se relit pas, et un banc qui dépendrait d'un fichier
    # d'images se casserait le jour où quelqu'un range `test/`. Format 4:3, assez
    # grand pour que le cadre ait une vraie surface où jouer le glissé.
    def self.png_uni(rouge, vert, bleu, largeur = 160, hauteur = 120)
      ligne = ([ 0 ] + ([ rouge, vert, bleu ] * largeur)).pack("C*")
      morceau = lambda do |type, data|
        [ data.bytesize ].pack("N") + type + data + [ Zlib.crc32(type + data) ].pack("N")
      end
      "\x89PNG\r\n\x1A\n".b +
        morceau.call("IHDR", [ largeur, hauteur, 8, 2, 0, 0, 0 ].pack("NNC5")) +
        morceau.call("IDAT", Zlib::Deflate.deflate(ligne * hauteur)) +
        morceau.call("IEND", "")
    end
  end

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Chantier avant après", kind: "design", creator: @user)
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

  # Deux visites du même coin, à six mois d'écart : le décor exact de l'ISC.
  def deux_dates
    [ ImmichClient::Media.new(id: "asset-mars", kind: "IMAGE", duration: nil, caption: "Le talus, mars",
                              taken_at: Time.zone.parse("2026-03-12 10:00"),
                              latitude: 50.3281, longitude: 4.8801),
      ImmichClient::Media.new(id: "asset-septembre", kind: "IMAGE", duration: nil, caption: "Le talus, septembre",
                              taken_at: Time.zone.parse("2026-09-04 10:00"),
                              latitude: 50.3281, longitude: 4.8801) ]
  end

  def une_seule_date
    [ ImmichClient::Media.new(id: "asset-matin", kind: "IMAGE", duration: nil, caption: "Le talus, le matin",
                              taken_at: Time.zone.parse("2026-03-12 09:00"),
                              latitude: 50.3281, longitude: 4.8801),
      ImmichClient::Media.new(id: "asset-soir", kind: "IMAGE", duration: nil, caption: "Le talus, le soir",
                              taken_at: Time.zone.parse("2026-03-12 18:00"),
                              latitude: 50.3281, longitude: 4.8801) ]
  end

  def avec_immich(medias, &block)
    client = ClientDeSonde.new(medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }, &block)
  end

  # 390 px POUR DE VRAI : `resize_to` ment (Chrome refuse de descendre sous
  # ~500 px, cf. #1215). L'émulation d'appareil change le viewport de MISE EN
  # PAGE, et on le VÉRIFIE avant de mesurer ou de capturer quoi que ce soit.
  #
  # #1358 — la pose est celle du socle (`emuler_viewport!`) : vérification de la
  # largeur OBTENUE, échelle à 1, et attente de l'événement `resize` (#1347)
  # avant que la boîte du cadre soit mesurée. L'émulation TACTILE reste ici :
  # c'est un réglage séparé, que le viewport ne porte pas.
  def rendre_le_viewport_mobile!
    emuler_viewport!(MOBILE_390.first, MOBILE_390.last, dpr: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled",
                                    enabled: true, maxTouchPoints: 1)
  end

  def rendre_le_viewport_desktop!
    rendre_la_fenetre_au_desktop!
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
  rescue StandardError
    nil
  end

  def capturer!(nom)
    chemin = Rails.root.join("tmp/screenshots/#{nom}.png")
    FileUtils.mkdir_p(File.dirname(chemin))
    page.save_screenshot(chemin)
  end

  # La boîte du cadre À L'ÉCRAN : c'est elle qui convertit un pixel de pointeur
  # en pourcentage de césure, donc c'est elle que l'oracle doit lire.
  def boite_du_cadre
    page.evaluate_script(<<~JS)
      (() => { const r = document.querySelector('[data-testid=compare-frame]').getBoundingClientRect()
               return { w: r.width, h: r.height } })()
    JS
  end

  def cesure_posee
    page.evaluate_script(
      "parseFloat((document.querySelector('[data-testid=compare-after]').style.clipPath || '').match(/[\\d.]+/g)?.pop() || 'NaN')"
    ).to_f
  end

  def position_annoncee
    find("[data-testid=compare-frame]", visible: :all)["data-worksite-compare-position"].to_f
  end

  # ══ Desktop 1440 — le geste, et sa mesure ═════════════════════════════════

  test "à 1440 px : le point de vue s'ouvre, la poignée se glisse, et la césure suit le lâcher" do
    avec_immich(deux_dates) do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)

      # 1. LE POINT DE VUE — nommé dans l'album ET dessiné sur le plan.
      assert_selector "[data-testid=viewpoints-block]", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid='viewpoint-#{CASE_CENTRE}']", visible: :all
      assert_selector "[data-worksite-compare-ready]", visible: :all, wait: ATTENTE_SERVEUR
      capturer! "1051-phase3-point-de-vue-desktop"

      # 2. ON L'OUVRE — et l'ADRESSE porte la comparaison, ce qui est tout le
      #    mécanisme de partage : ce n'est pas un état de navigateur, c'est
      #    l'URL qui a produit la page.
      find("[data-testid='compare-open-#{CASE_CENTRE}']").click
      assert_selector "[data-testid=worksite-compare]", wait: ATTENTE_SERVEUR
      assert_includes page.current_url, "viewpoint=#{CGI.escape(CASE_CENTRE)}"
      assert_selector "[data-worksite-compare-ready]", visible: :all, wait: ATTENTE_SERVEUR

      # #1350 — le défilement refait sa capture sous la reprise partagée ; le
      # nœud que le glissé Selenium utilise ensuite est capturé APRÈS, donc frais.
      sur_le_noeud_vivant!("cadre de comparaison") do
        page.execute_script("arguments[0].scrollIntoView({ block: 'center' })",
                            find("[data-testid=compare-frame]"))
      end
      cadre = find("[data-testid=compare-frame]")
      boite = boite_du_cadre
      assert boite["w"].to_f > 100, "sans surface, le glissé ne prouverait rien (#{boite.inspect})"
      assert_in_delta 50.0, position_annoncee, 0.5, "la césure doit partir au milieu"

      # 3. LE GLISSÉ, JOUÉ. Plusieurs étapes : un seul saut ne produit aucun
      #    `pointermove` intermédiaire. Et on lâche à GAUCHE du milieu.
      dx = -(boite["w"] * 0.25).round
      page.driver.browser.action
          .move_to(cadre.native, 0, 0)
          .click_and_hold
          .move_by((dx / 2).round, 0)
          .move_by(dx - (dx / 2).round, 0)
          .release.perform

      attendue = 50.0 + (dx.to_f / boite["w"] * 100)
      assert_eventually(true) { (position_annoncee - attendue).abs < 4 }
      assert_in_delta attendue, position_annoncee, 4,
                      "la césure ne suit pas l'endroit du lâcher"
      assert_in_delta position_annoncee, cesure_posee, 1.0,
                      "l'attribut annonce une chose et l'image en montre une autre"
      capturer! "1051-phase3-glissement-desktop"

      # 4. LE CLAVIER — le glissé n'est pas le seul chemin, et c'est le seul
      #    point où on peut le prouver.
      avant_clavier = position_annoncee
      find("[data-testid=compare-range]").send_keys(:arrow_right)
      assert_eventually(true) { position_annoncee > avant_clavier }

      # 5. FERMER, c'est revenir à une adresse qui dit la vérité.
      find("[data-testid=compare-close]").click
      assert_no_selector "[data-testid=worksite-compare]", wait: ATTENTE_SERVEUR
      assert_not_includes page.current_url, "viewpoint="
    end
  end

  test "à 1440 px : une seule date ne propose RIEN — ni bloc, ni anneau, ni curseur" do
    avec_immich(une_seule_date) do
      sign_in_as @user
      page.driver.browser.manage.window.resize_to(*DESKTOP)
      visit project_worksite_photos_path(@design)

      assert_selector "[data-testid=album-list]", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=viewpoints-block]"
      assert_no_selector "[data-testid^=compare-open-]", visible: :all
      assert_no_selector "[data-testid=worksite-compare]", visible: :all
      capturer! "1051-phase3-une-seule-date-desktop"
    end
  end

  # ══ Mobile 390 — le même geste, au doigt ══════════════════════════════════

  test "à 390 px : le point de vue, le glissement et l'état « une seule date »" do
    avec_immich(deux_dates) do
      sign_in_as @user
      rendre_le_viewport_mobile!
      visit project_worksite_photos_path(@design)
      assert_equal MOBILE_390.first, page.evaluate_script("document.documentElement.clientWidth"),
                   "le viewport mobile n'a pas pris — la capture ne dirait rien de 390 px"

      assert_selector "[data-testid=viewpoints-block]", wait: ATTENTE_SERVEUR
      assert_selector "[data-worksite-compare-ready]", visible: :all, wait: ATTENTE_SERVEUR
      # À 390 px les trois zones s'empilent : sans ce cadrage, la capture ne
      # montrerait que le plan, et « le geste livré » resterait sous le pli.
      page.execute_script("arguments[0].scrollIntoView({ block: 'center' })",
                          find("[data-testid=viewpoints-block]"))
      capturer! "1051-phase3-point-de-vue-mobile"

      visit project_worksite_photos_path(@design, viewpoint: CASE_CENTRE)
      assert_selector "[data-testid=worksite-compare]", wait: ATTENTE_SERVEUR
      assert_selector "[data-worksite-compare-ready]", visible: :all, wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=compare-range]"
      capturer! "1051-phase3-glissement-mobile"
    end

    avec_immich(une_seule_date) do
      visit project_worksite_photos_path(@design)
      assert_selector "[data-testid=album-list]", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=viewpoints-block]"
      page.execute_script("arguments[0].scrollIntoView({ block: 'center' })",
                          find("[data-testid=album-list]"))
      capturer! "1051-phase3-une-seule-date-mobile"
    end
  end
end
