require "test_helper"

# ISC-932 (#1051, phase 3) — L'AVANT / APRÈS AU MÊME ENDROIT.
#
# Le geste que tout le monde vient chercher devant un album de chantier : poser
# deux vues du même endroit à deux dates l'une sur l'autre. C'est la matière des
# rapports client, et la preuve visible qu'un jardin-forêt prend.
#
# Ce que ce banc tient, dans l'ordre exact de la probe de l'ISC :
#   · deux photos au même point à DEUX DATES rendent un glissement ;
#   · une SEULE date n'en rend AUCUN — pas de curseur inerte, pas de bouton
#     qu'on presserait pour rien ;
#   · l'URL ROUVRE LA MÊME COMPARAISON, parce que la comparaison EST l'URL.
#
# Et les trois invariants que l'epic ne négocie pas :
#   · le regroupement se fait EN BASE, en une requête d'ensemble, jamais photo
#     par photo en Ruby ;
#   · aucun chantier ne voit celui d'un autre hub ;
#   · rien, jamais, ne part vers Immich.
class ConceptioWorksiteCompareTest < ActionDispatch::IntegrationTest
  # Le client de sonde NOTE ce qu'on lui demande : c'est ce journal qui rend
  # « aucune écriture vers Immich » vérifiable au lieu d'affirmable. Il hérite du
  # vrai client — ce sont les méthodes du produit qu'on éprouve.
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
    def album_media(_album_id) = note(:album_media) { [ @medias, false ] }
    def thumbnail(_asset_id) = note(:thumbnail) { { body: "octets", content_type: "image/jpeg" } }

    private

    def note(nom) = (@appels << nom) && yield
  end

  # La scène fait 40 m × 25 m, et le côté d'une case vaut 3 m : les cases
  # mesurent donc 0,075 × 0,12 en fractions. Les coordonnées choisies ci-dessous
  # sont DÉLIBÉRÉES — (0,50 ; 0,50) et (0,505 ; 0,505) tombent dans la case
  # « 6.4 », (0,90 ; 0,20) dans la case « 12.1 ». Un banc qui poserait des
  # fractions au hasard mesurerait la chance, pas le regroupement.
  CASE_CENTRE = "6.4".freeze
  CASE_COIN = "12.1".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Chantier avant après", kind: "design",
                              creator: @user, access: "all_access")
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @scene = @concept.recordable
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Les médias sont RECONSTRUITS à chaque appel, comme Immich les reconstruit à
  # chaque lecture : Terranova ne garde aucune ligne par photo.
  def media(id, prise, lat: nil, lng: nil)
    ImmichClient::Media.new(id: id, kind: "IMAGE", duration: nil, caption: nil,
                            taken_at: prise && Time.zone.parse(prise),
                            latitude: lat, longitude: lng)
  end

  # Toutes au MÊME point : avec un seul couple de coordonnées, la médiane de
  # l'album EST ce point, donc toutes se projettent au centre de la scène.
  def geolocalisee(id, prise) = media(id, prise, lat: 50.3281, lng: 4.8801)

  # Une photo sans coordonnées, POSÉE à la main (phase 1). Le placement se fait
  # sur la scène, jamais dans Immich.
  def posee(id, prise, x:, y:)
    @scene.place_media!(asset_id: id, x: x, y: y)
    media(id, prise)
  end

  def avec_immich(medias:)
    client = ClientDeSonde.new(medias: medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) { yield client }
  end

  def voir(medias:, **params)
    avec_immich(medias: medias) { get project_worksite_photos_path(@design, **params) }
    assert_response :success
  end

  # ══ 1. Deux dates au même endroit rendent un glissement ═══════════════════

  test "deux photos au même point à DEUX DATES offrent un avant / après" do
    voir(medias: [ geolocalisee("mars", "2026-03-12 10:00"),
                   geolocalisee("septembre", "2026-09-04 10:00") ])

    assert_select "[data-testid=viewpoints-block]", 1, "un point de vue à deux dates doit s'annoncer"
    assert_select "[data-testid='compare-open-#{CASE_CENTRE}']", 1
    assert_select "[data-testid='viewpoint-#{CASE_CENTRE}']", 1, "et se voir SUR LE PLAN, là où on regarde"
  end

  test "le glissement se rend vraiment : les deux images, les deux dates, le curseur" do
    voir(medias: [ geolocalisee("mars", "2026-03-12 10:00"),
                   geolocalisee("septembre", "2026-09-04 10:00") ],
         viewpoint: CASE_CENTRE)

    assert_select "[data-testid=worksite-compare][open]", 1, "l'URL demande la comparaison : elle est ouverte"
    assert_select "[data-testid=compare-before][data-asset-id=mars]", 1
    assert_select "[data-testid=compare-after][data-asset-id=septembre]", 1
    assert_select "[data-testid=compare-range]", 1, "le glissement doit rester jouable au clavier"
    assert_select "[data-testid=compare-handle]", 1
    assert_select "[data-testid=compare-before-label]", /12 mar/
    assert_select "[data-testid=compare-after-label]", /4 sep/
  end

  test "le glissement oppose la PLUS ANCIENNE à la PLUS RÉCENTE, pas une date du milieu" do
    voir(medias: [ geolocalisee("milieu", "2026-06-01 10:00"),
                   geolocalisee("fin", "2026-09-04 10:00"),
                   geolocalisee("debut", "2026-03-12 10:00") ],
         viewpoint: CASE_CENTRE)

    assert_select "[data-testid=compare-before][data-asset-id=debut]", 1
    assert_select "[data-testid=compare-after][data-asset-id=fin]", 1
    assert_select "[data-testid=compare-before][data-asset-id=milieu]", 0
    assert_select "[data-testid=compare-after][data-asset-id=milieu]", 0
  end

  # ══ 2. Une seule date ne propose RIEN ═════════════════════════════════════

  test "un point de vue à UNE SEULE DATE ne propose rien plutôt qu'un curseur inerte" do
    voir(medias: [ geolocalisee("matin", "2026-03-12 09:00"),
                   geolocalisee("midi", "2026-03-12 12:00"),
                   geolocalisee("soir", "2026-03-12 18:00") ])

    assert_select "[data-testid=viewpoints-block]", 0, "trois photos du même matin ne racontent aucune transformation"
    assert_select "[data-testid^=compare-open-]", 0
    assert_select "[data-testid^=viewpoint-]", 0, "pas d'anneau sur le plan non plus"
    assert_select "[data-testid=worksite-compare]", 0
  end

  test "une clé qui désigne un point de vue à une seule date n'ouvre AUCUN glissement, et le dit" do
    voir(medias: [ geolocalisee("seule", "2026-03-12 09:00") ], viewpoint: CASE_CENTRE)

    assert_select "[data-testid=worksite-compare]", 0
    assert_select "[data-testid=compare-gone]", 1, "un lien mort doit l'avouer, pas se taire"
  end

  test "une photo sans date ne peut former aucun avant / après" do
    voir(medias: [ geolocalisee("datee", "2026-03-12 09:00"), geolocalisee("sans-date", nil) ])

    assert_select "[data-testid=viewpoints-block]", 0,
      "sans date, il n'y a ni avant ni après — une deuxième photo ne suffit pas"
  end

  # ══ 3. L'URL rouvre la MÊME comparaison ═══════════════════════════════════

  test "l'URL rouvre la même comparaison — deux lectures, le même couple" do
    medias = [ geolocalisee("mars", "2026-03-12 10:00"), geolocalisee("septembre", "2026-09-04 10:00") ]

    voir(medias: medias, viewpoint: CASE_CENTRE)
    premiere = css_select("[data-testid=worksite-compare]").first["data-viewpoint"]
    avant = css_select("[data-testid=compare-before]").first["data-asset-id"]
    apres = css_select("[data-testid=compare-after]").first["data-asset-id"]

    # Le lien de partage, relu et REJOUÉ : c'est lui qu'on colle dans un rapport.
    lien = css_select("[data-testid=compare-permalink]").first["href"]
    assert_includes lien, "viewpoint=#{CGI.escape(CASE_CENTRE)}"
    assert lien.start_with?("http"), "un lien collé dans un rapport doit être absolu — vu : #{lien}"

    avec_immich(medias: medias) { get lien }
    assert_response :success
    assert_equal premiere, css_select("[data-testid=worksite-compare]").first["data-viewpoint"]
    assert_equal avant, css_select("[data-testid=compare-before]").first["data-asset-id"]
    assert_equal apres, css_select("[data-testid=compare-after]").first["data-asset-id"]
  end

  test "fermer, c'est revenir à la même page SANS la comparaison" do
    voir(medias: [ geolocalisee("mars", "2026-03-12 10:00"),
                   geolocalisee("septembre", "2026-09-04 10:00") ],
         viewpoint: CASE_CENTRE)

    ferme = css_select("[data-testid=compare-close]").first["href"]
    assert_not_includes ferme, "viewpoint", "l'adresse doit toujours dire la vérité de ce qui est ouvert"
    assert_equal project_worksite_photos_path(@design), ferme
  end

  test "la comparaison garde les filtres en cours — on ne perd pas son tri en comparant" do
    voir(medias: [ geolocalisee("mars", "2026-03-12 10:00"), geolocalisee("mai", "2026-05-12 10:00") ],
         year: 2026, kind: "IMAGE")

    ouvrir = css_select("[data-testid='compare-open-#{CASE_CENTRE}']").first["href"]
    assert_includes ouvrir, "year=2026"
    assert_includes ouvrir, "kind=IMAGE"
  end

  # ══ 4. Le regroupement : par proximité, et EN BASE ════════════════════════

  test "deux endroits éloignés font DEUX points de vue, pas un" do
    medias = [ posee("centre-mars", "2026-03-12 10:00", x: 0.5, y: 0.5),
               posee("centre-sept", "2026-09-04 10:00", x: 0.505, y: 0.505),
               posee("coin-mars", "2026-03-12 11:00", x: 0.9, y: 0.2),
               posee("coin-sept", "2026-09-04 11:00", x: 0.902, y: 0.202) ]
    voir(medias: medias)

    assert_select "[data-testid='compare-open-#{CASE_CENTRE}']", 1
    assert_select "[data-testid='compare-open-#{CASE_COIN}']", 1
    assert_select "[data-testid^=compare-open-]", 2, "deux endroits, deux points de vue"
  end

  test "une position posée à la main entre dans un point de vue comme une position GPS" do
    medias = [ geolocalisee("gps-mars", "2026-03-12 10:00"),
               posee("main-sept", "2026-09-04 10:00", x: 0.5, y: 0.5) ]
    voir(medias: medias)

    assert_select "[data-testid='compare-open-#{CASE_CENTRE}']", 1,
      "punir le geste de la phase 1 en refusant ses photos au regroupement n'aurait aucun sens"
  end

  test "sans scène calée à l'échelle, aucun point de vue — trois mètres n'y veulent rien dire" do
    @scene.update!(width_m: nil, height_m: nil)
    voir(medias: [ geolocalisee("mars", "2026-03-12 10:00"), geolocalisee("septembre", "2026-09-04 10:00") ])

    assert_select "[data-testid=viewpoints-block]", 0
  end

  # L'EXIGENCE LITTÉRALE DE L'ISC : « en base et non en Ruby photo par photo ».
  # On écoute les requêtes émises pendant le rendu d'une page de dix photos. S'il
  # y en avait une par photo, il y en aurait dix ; s'il n'y en avait aucune, le
  # regroupement serait retourné en Ruby.
  test "le regroupement est UNE requête d'ensemble, pas une boucle Ruby" do
    requetes = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      requetes << payload[:sql] if payload[:sql].to_s.include?("worksite_viewpoints")
    end

    medias = 10.times.map { |i| geolocalisee("photo-#{i}", "2026-0#{(i % 8) + 1}-12 10:00") }
    voir(medias: medias)

    assert_equal 1, requetes.size, "dix photos, une seule requête de regroupement — vu : #{requetes.size}"
    assert_match(/GROUP BY/, requetes.first, "le regroupement doit être fait par PostgreSQL, pas par Ruby")
    assert_match(/count\(DISTINCT taken_on\)/, requetes.first, "les dates se comptent en base")
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement) if abonnement
  end

  # ══ 5. L'isolation des hubs ═══════════════════════════════════════════════

  # `visible_to` ne bouge pas dans cette phase — le point de vue est DÉRIVÉ de
  # l'album, il n'ajoute aucune ligne ni aucune surface. Ce banc le mesure quand
  # même, parce qu'une régression sur la porte de l'écran se lirait ici et nulle
  # part ailleurs : un paramètre `viewpoint` ne doit pas devenir un chemin
  # oblique vers le chantier d'un autre hub.
  test "un chantier d'un autre hub n'existe pas, même avec une clé de comparaison" do
    autre_hub = hubs(:catalunya)
    autre = Project.create!(hub: autre_hub, name: "Chantier d'à côté", kind: "design",
                            creator: users(:two), access: "all_access")
    autre.install_tool!(kind: "plan", creator: users(:two))

    avec_immich(medias: []) { get project_worksite_photos_path(autre, viewpoint: CASE_CENTRE) }
    assert_response :not_found
  end

  # ══ 6. Aucune écriture vers Immich ════════════════════════════════════════

  test "ouvrir, comparer et fermer ne parle JAMAIS à Immich en écriture" do
    medias = [ geolocalisee("mars", "2026-03-12 10:00"), geolocalisee("septembre", "2026-09-04 10:00") ]

    avec_immich(medias: medias) do |client|
      get project_worksite_photos_path(@design)
      get project_worksite_photos_path(@design, viewpoint: CASE_CENTRE)
      get project_worksite_photos_path(@design)

      assert client.appels.all? { |appel| %i[albums album album_media thumbnail].include?(appel) },
        "seules des lectures sont permises ; vu : #{client.appels.uniq.inspect}"
    end

    assert_equal "album-123", @scene.reload.album_id
    assert_equal "Chantier 2026", @scene.album_name
    assert_equal({}, @scene.album_offset, "comparer ne décale rien")
  end

  # L'invariante mesurée sur la SOURCE du chemin neuf, comme aux phases 1 et 2 :
  # le `rg` de la PR dit la même chose ; ce test le garde dans le temps.
  test "le chemin de la comparaison n'ouvre aucune route vers Immich" do
    sources = {
      "app/models/worksite_viewpoints.rb" => %w[COTE_M comparable?],
      "app/javascript/controllers/worksite_compare_controller.js" => %w[clipPath]
    }
    sources.each do |chemin, temoins|
      source = File.read(Rails.root.join(chemin))
      temoins.each { |t| assert_includes source, t, "#{chemin} doit bien porter le geste de comparaison" }
      assert_no_match(/ImmichClient\.new[^\n]*\.(post|put|patch|delete)/, source, chemin)
    end

    js = File.read(Rails.root.join("app/javascript/controllers/worksite_compare_controller.js"))
    assert_no_match(/fetch\(|XMLHttpRequest|photos\.semisto|immich/i, js.gsub(%r{^\s*//.*$}, ""),
                    "le glissement ne parle à personne : il déplace une césure, et c'est tout")
  end
end
