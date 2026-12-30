require "test_helper"

# ISC-925→929 (#1050) — LES SOUS-PAGES DE « CONCEPTION » ENTRENT DANS LE PROJET.
#
# Depuis l'epic #1014, « Conception » est un OUTIL DU PROJET : sa page racine rend
# dans le shell Projecto avec sa barre permanente et son fil « Projet ›
# Conception ». Ses sous-pages — analyse, devis (liste et fiche), suivi, photos de
# chantier — étaient restées en arrière : un petit lien « retour » et un titre,
# sans barre ni fil. On y arrivait sans savoir de quel projet on parlait.
#
# Ce que ce banc tient, et qu'aucune capture ne prouverait :
#   ISC-925 — les cinq écrans portent la barre, et CHAQUE MAILLON du fil mène là
#             où il annonce (on suit les liens, on ne lit pas leur libellé) ;
#   ISC-926 — les trois gestes d'album ont quitté l'en-tête pour le ··· , en
#             gardant leur méthode, leur cible et leur CONFIRMATION ;
#   ISC-928 — un média `VIDEO` se sert comme une vidéo, octets compris (relais
#             borné, `Range` relayé) ;
#   ISC-929 — la légende dit d'où elle vient et où la changer, sans qu'un seul
#             champ d'édition apparaisse et sans qu'une écriture vers Immich
#             ait été ajoutée.
class ConceptioWorksiteShellTest < ActionDispatch::IntegrationTest
  # Un client de sonde : le vrai parle à une instance Immich, qu'aucun banc n'a.
  # Il hérite du vrai pour garder `web_url` / `album_web_url` — ce sont EUX qu'on
  # éprouve (ISC-929), les réécrire ici prouverait le double, pas le produit.
  class ClientDeSonde < ImmichClient
    attr_accessor :derniere_plage

    def initialize(medias: [], chunk: :absent)
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = medias
      @chunk = chunk
    end

    def configured? = true
    def albums = [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ]
    def album(id) = albums.find { |a| a[:id] == id }
    def album_media(_album_id) = [ @medias, false ]
    def thumbnail(_asset_id) = { body: "octets", content_type: "image/jpeg" }

    def video_chunk(_asset_id, range: nil)
      self.derniere_plage = range
      raise ImmichClient::Error, "pas de vidéo dans ce décor" if @chunk == :absent
      @chunk
    end
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Terranova", kind: "design",
                              creator: @user, access: "all_access")
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    @scene.update!(width_m: 40, height_m: 25)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def avec_immich(medias: [], chunk: :absent)
    client = ClientDeSonde.new(medias: medias, chunk: chunk)
    # L'ORDRE COMPTE : `ClientDeSonde` hérite d'`ImmichClient`, donc de ses
    # méthodes de classe. Stubber `new` d'abord ferait boucler `ClientDeSonde.new`
    # sur lui-même. On construit, PUIS on stubbe.
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) { yield client }
  end

  def media(id, kind: "IMAGE", caption: nil, duration: nil, lat: 50.3281, lng: 4.8801)
    ImmichClient::Media.new(id: id, kind: kind, duration: duration, caption: caption,
                            taken_at: Time.zone.parse("2026-05-01 10:00"), latitude: lat, longitude: lng)
  end

  # ── ISC-925 — les cinq sous-pages entrent dans le projet ───────────────────

  # Les cinq écrans du périmètre, et l'endroit d'où on les atteint.
  def ecrans
    quote = quote_recording
    { project_analysis_path(@design) => nil,
      project_quotes_path(@design) => nil,
      project_quote_path(@design, quote) => I18n.t("conceptio.quotes.title"),
      project_follow_up_path(@design) => nil,
      project_worksite_photos_path(@design) => nil }
  end

  def quote_recording
    post project_quotes_path(@design),
         params: { title: "Devis Terranova", vat_rate: "21",
                   lines: { "0" => { description: "Plants", quantity: "3", unit: "plant", unit_price: "10" } } }
    @design.recordings.active.where(recordable_type: "Quote").order(:id).last
  end

  test "les cinq sous-pages portent la barre permanente et le fil du projet" do
    ecrans.each do |chemin, maillon_intermediaire|
      get chemin
      assert_response :success, chemin

      assert_select "[data-testid=perma-toolbar]", 1,
                    "#{chemin} n'a pas la barre permanente : on y arrive sans savoir de quel projet il s'agit"

      liens = css_select("[data-testid=perma-crumbs] a")
      libelles = liens.map { |a| a.text.strip }
      attendus = [ "Terranova", @concept.title, maillon_intermediaire ].compact
      assert_equal attendus, libelles,
                   "#{chemin} : le fil doit nommer le projet, puis l'outil Conception#{" puis #{maillon_intermediaire}" if maillon_intermediaire}"

      # Le PARENT de chaque sous-page est la page de l'OUTIL, pas la lentille.
      assert_equal project_path(@design), liens.first["href"], "#{chemin} : le 1er maillon est le projet"
      assert_equal concept_path(@concept), liens[1]["href"], "#{chemin} : le 2e maillon est la page de l'outil"
    end
  end

  # « Chaque maillon menant où il annonce » : on les SUIT, on ne lit pas leur
  # libellé. Un fil correct qui pointe à côté se lit comme un fil correct.
  test "chaque maillon du fil mène vraiment où il annonce" do
    get project_worksite_photos_path(@design)
    liens = css_select("[data-testid=perma-crumbs] a").map { |a| a["href"] }

    # Le premier maillon est le projet : sa page ordinaire est l'accueil React, la v1 reste servie en `?ancienne=1`.
    assert_equal project_path(@design), liens.first
    get liens.first
    assert_redirected_to "/app/projects/#{@design.id}"
    get liens.first, params: { ancienne: 1 }
    assert_response :success
    assert_select "h1", text: /Terranova/

    get liens[1]
    assert_response :success
    assert_select "h1", text: @concept.title
  end

  test "le petit lien retour a disparu des cinq écrans" do
    ecrans.each_key do |chemin|
      get chemin
      assert_select "a", text: I18n.t("conceptio.worksite.title"), count: 0
      assert_no_match(/← Conception/, response.body,
                      "#{chemin} garde son lien « retour » : le fil le dit mieux et survit au défilement")
    end
  end

  # Un design SANS outil `plan` (import ancien, projet reclassé) ne doit pas
  # tomber : le fil s'arrête au projet plutôt que d'annoncer un maillon mort.
  test "sans outil Conception posé, le fil s'arrête au projet au lieu de casser" do
    nu = Project.create!(hub: @hub, name: "Design sans plan", kind: "design",
                         creator: @user, access: "all_access")

    get project_analysis_path(nu)
    assert_response :success
    liens = css_select("[data-testid=perma-crumbs] a")
    assert_equal [ "Design sans plan" ], liens.map { |a| a.text.strip }
    assert_equal project_path(nu), liens.first["href"]
  end

  # ── ISC-926 — les gestes d'album passent dans le ··· ───────────────────────

  test "les trois gestes d'album vivent dans le menu ···, dans l'ordre, et non dans l'en-tête" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    avec_immich(medias: [ media("a") ]) do
      get project_worksite_photos_path(@design)
    end
    assert_response :success

    panneau = css_select("[data-testid=overflow-panel]").first
    assert panneau, "la page n'a pas de menu ···"
    ordre = panneau.css("[data-testid]").map { |n| n["data-testid"] }
                   .select { |id| %w[refresh-album open-immich detach-album].include?(id) }
    assert_equal %w[refresh-album open-immich detach-album], ordre,
                 "les trois gestes doivent être dans le ··· , dans cet ordre"

    # Et NULLE PART ailleurs : un geste laissé dans l'en-tête ferait deux vérités.
    assert_select "[data-testid=perma-toolbar] [data-testid=refresh-album]", 1
    assert_equal 1, css_select("[data-testid=refresh-album]").size
    assert_equal 1, css_select("[data-testid=detach-album]").size
    assert_equal 1, css_select("[data-testid=open-immich]").size

    # L'en-tête garde ce qui DIT — le nom de l'album et sa fraîcheur.
    assert_select "[data-testid=album-name]", text: "Chantier 2026"
  end

  test "les trois gestes gardent leur méthode, leur cible et la confirmation du détachement" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    avec_immich(medias: [ media("a") ]) { get project_worksite_photos_path(@design) }

    rafraichir = css_select("[data-testid=refresh-album]").first
    assert_equal "button", rafraichir.name, "« Rafraîchir » reste un PATCH, pas un lien"
    formulaire = css_select("form:has([data-testid=refresh-album])").first
    assert_equal project_worksite_photos_path(@design), formulaire["action"]
    assert_equal "patch", formulaire.css("input[name=_method]").first["value"]

    immich = css_select("[data-testid=open-immich]").first
    assert_equal "https://photos.test/albums/album-123", immich["href"]
    assert_equal "_blank", immich["target"]
    assert_equal "noopener", immich["rel"]

    detacher = css_select("form:has([data-testid=detach-album])").first
    assert_equal I18n.t("conceptio.worksite.confirm_detach"), detacher["data-turbo-confirm"],
                 "un détachement silencieux depuis un menu serait pire qu'aujourd'hui"
    assert_equal "1", detacher.css("input[name=detach]").first["value"]
  end

  # Le geste n'est pas seulement RENDU dans le menu : il fait toujours ce qu'il
  # dit. On l'exerce depuis la cible que le menu porte.
  test "les gestes exercés depuis le menu font toujours ce qu'ils disent" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    avant = @scene.reload.album_synced_at
    travel 1.minute do
      patch project_worksite_photos_path(@design)
    end
    assert_operator @scene.reload.album_synced_at, :>, avant, "« Rafraîchir » relit"

    patch project_worksite_photos_path(@design), params: { detach: "1" }
    assert_nil @scene.reload.album_id, "« Détacher » détache"
  end

  # ── ISC-928 — une vidéo de l'album se lit ─────────────────────────────────

  test "un média VIDEO se rend comme une vidéo, avec sa durée et sa source" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    clip = media("vid-1", kind: "VIDEO", duration: "00:01:23.450000", caption: "La haie après taille")

    avec_immich(medias: [ clip ]) { get project_worksite_photos_path(@design) }
    assert_response :success

    # La visionneuse a une surface vidéo — avant, elle n'avait qu'un `<img>` et
    # une vidéo s'ouvrait sur son image fixe, sans que rien ne le dise.
    assert_select "[data-testid=worksite-viewer] video[controls]", 1

    # La vignette de la grille ANNONCE sa durée.
    assert_select "[data-testid=media-kind-vid-1]", text: /1:23/

    charge = JSON.parse(css_select("#worksite-media").first["data-medias"])
    entree = charge.find { |m| m["id"] == "vid-1" }
    assert entree["video"], "le média doit se déclarer vidéo"
    assert_equal "1:23", entree["duration"]
    assert_equal video_project_worksite_photos_path(@design, asset_id: "vid-1"), entree["source"],
                 "sans source, le lecteur s'ouvrirait vide"
  end

  test "le relais de vidéo sert une tranche et relaie la plage demandée" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    tranche = ImmichClient::VideoChunk.new(status: 206, body: "OCTETS", content_type: "video/mp4",
                                           content_range: "bytes 0-5/1024", total_bytes: 1024)

    avec_immich(chunk: tranche) do |client|
      get video_project_worksite_photos_path(@design, asset_id: "vid-1"),
          headers: { "Range" => "bytes=0-" }
      assert_equal "bytes=0-", client.derniere_plage, "la plage du navigateur doit arriver telle quelle au client"
    end

    assert_response :partial_content
    assert_equal "OCTETS", response.body
    assert_equal "video/mp4", response.media_type
    assert_equal "bytes", response.headers["Accept-Ranges"],
                 "sans Accept-Ranges, un 206 ne sert à rien : le navigateur ne redemandera pas la suite"
    assert_equal "bytes 0-5/1024", response.headers["Content-Range"]
  end

  test "une vidéo qu'Immich refuse de servir répond 502, jamais un lecteur muet" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    avec_immich(chunk: nil) do
      get video_project_worksite_photos_path(@design, asset_id: "vid-1")
    end
    assert_response :bad_gateway
  end

  test "le relais de vidéo reste dans le hub et dans le projet" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    autre_hub = hubs(:catalunya)
    etranger = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "design",
                               creator: users(:two), access: "all_access")

    avec_immich(chunk: nil) do
      get video_project_worksite_photos_path(etranger, asset_id: "vid-1")
    end
    assert_response :not_found
  end

  # ── ISC-929 — la légende dit d'où elle vient et où la changer ──────────────

  test "la visionneuse porte un lien vers la PHOTO dans Immich, et aucun champ d'édition" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    avec_immich(medias: [ media("asset-9", caption: "Le talus, mai") ]) do
      get project_worksite_photos_path(@design)
    end
    assert_response :success

    lien = css_select("[data-testid=viewer-immich-link]").first
    assert lien, "sans ce lien, la légende se lit sans qu'on sache où la changer"
    assert_equal I18n.t("conceptio.worksite.viewer_edit_caption"), lien.text.strip

    charge = JSON.parse(css_select("#worksite-media").first["data-medias"])
    assert_equal "https://photos.test/photos/asset-9", charge.first["immich"],
                 "le lien vise l'ASSET : on tombe sur la photo qu'on regarde, pas sur l'album"

    # ── LECTURE SEULE (décision Michael du 2026-09-02) ───────────────────────
    #
    # LA GARDE DIT MAINTENANT CE QU'ELLE VOULAIT DIRE. Elle exigeait « aucun
    # input, aucun textarea, aucun formulaire dans la visionneuse », et c'était
    # une paraphrase de l'époque où la visionneuse ne faisait que MONTRER. Elle
    # a cessé d'être juste le jour où la visionneuse a gagné des GESTES :
    # rattacher une photo à ce qu'elle montre (#1051, ISC-931), puis lui
    # demander une détection d'espèces (#1327, ISC-1396). Ces formulaires-là
    # écrivent dans TERRANOVA — ils n'ont rien à voir avec ce que l'ISC-929
    # protège, et la garde d'origine ne les attrapait ici que par accident (le
    # décor de CE test n'a ni plant ni élément de calque, donc le formulaire de
    # rattachement ne se rendait pas).
    #
    # Ce qui est protégé, et qui ne bouge pas : la LÉGENDE ne s'édite pas ici,
    # et RIEN ne part vers Immich. Deux affirmations vérifiables, au lieu d'une
    # approximation qui rougit sur un geste légitime.
    champs = css_select("[data-testid=worksite-viewer] input, [data-testid=worksite-viewer] textarea")
    editeurs_de_legende = champs.select { |c| c["name"].to_s.match?(/caption|legende|description/i) }
    assert_empty editeurs_de_legende,
                 "la légende reste en lecture seule : elle se change dans Immich, pas ici"
    assert_select "[data-testid=worksite-viewer] [contenteditable]", 0,
                  "ni champ nommé, ni bloc rendu éditable en douce"

    cibles = css_select("[data-testid=worksite-viewer] form").map { |f| f["action"].to_s }
    assert cibles.none? { |action| action.include?("photos.test") },
           "aucun formulaire de la visionneuse ne part vers Immich — on n'y écrit jamais"
  end

  test "une photo sans légende se voit annoncer son invite, jamais un vide" do
    @scene.link_album!(id: "album-123", name: "Chantier 2026")
    avec_immich(medias: [ media("asset-nu") ]) { get project_worksite_photos_path(@design) }

    assert_equal I18n.t("conceptio.worksite.no_caption"),
                 css_select("#worksite-media").first["data-no-caption-label"],
                 "l'invite grise vient du serveur : la traduire côté JS la sortirait d'I18n"
  end

  # L'INVARIANTE, mesurée sur la SOURCE. « Aucune écriture dans Immich, jamais »
  # est écrit en toutes lettres dans le contrôleur ; ce test le rend probeable.
  test "aucune écriture vers Immich n'a été ajoutée" do
    source = File.read(Rails.root.join("app/lib/immich_client.rb"))

    assert_no_match(/Net::HTTP::(Put|Patch|Delete)/, source,
                    "le client Immich reste en LECTURE SEULE : pas de PUT, PATCH ni DELETE")
    assert_equal [ "/api/search/metadata" ], source.scan(/post\("([^"]+)"/).flatten.uniq,
                 "le seul POST du client est la RECHERCHE de métadonnées — une lecture déguisée en POST"
  end
end
