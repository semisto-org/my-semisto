require "test_helper"

# ISC-930 (#1051, phase 1) — LES PHOTOS SANS POSITION SE PLACENT À LA MAIN.
#
# Le défaut : une photo sans coordonnées (GPS coupé, photo d'un tiers, scan)
# n'apparaît pas sur le plan, et RIEN ne le dit. Elle existe dans l'album et
# disparaît de la carte en silence.
#
# Ce que ce banc tient, dans l'ordre de la probe de l'ISC :
#   · le tiroir NOMME ce qui manque (« N photos sans position ») ;
#   · une photo déposée est PERSISTÉE côté Terranova, jamais dans Immich ;
#   · elle est RETROUVÉE après un « Rafraîchir » — parce que la clé de
#     rattachement est l'identifiant Immich et non un identifiant local, qui
#     serait perdu à la relecture ;
#   · elle se DISTINGUE d'une position GPS (forme, couleur, trait) ;
#   · et elle SE RETIRE.
class ConceptioWorksitePlacementTest < ActionDispatch::IntegrationTest
  # Le client de sonde : aucun banc n'a d'instance Immich. Il HÉRITE du vrai —
  # ce sont les méthodes du produit qu'on éprouve, pas un double.
  class ClientDeSonde < ImmichClient
    def initialize(medias: [])
      super(url: "https://photos.test", api_key: "cle-de-sonde")
      @medias = medias
    end

    def configured? = true
    def albums = [ { id: "album-123", name: "Chantier 2026", count: @medias.size } ]
    def album(id) = albums.find { |a| a[:id] == id }
    def album_media(_album_id) = [ @medias, false ]
    def thumbnail(_asset_id) = { body: "octets", content_type: "image/jpeg" }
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
    @scene.update!(width_m: 40, height_m: 25)
    @scene.link_album!(id: "album-123", name: "Chantier 2026")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Les médias sont RECONSTRUITS à chaque appel — comme Immich les reconstruit à
  # chaque lecture. C'est exactement ce qui rend la clé locale impossible : aucun
  # de ces objets ne survit à la requête.
  def media(id, lat: nil, lng: nil, kind: "IMAGE", caption: nil)
    ImmichClient::Media.new(id: id, kind: kind, duration: nil, caption: caption,
                            taken_at: Time.zone.parse("2026-05-01 10:00"),
                            latitude: lat, longitude: lng)
  end

  def geolocalisee(id) = media(id, lat: 50.3281, lng: 4.8801)

  def avec_immich(medias:)
    client = ClientDeSonde.new(medias: medias)
    stub_singleton(ImmichClient, :new, ->(*_a, **_kw) { client }) { yield client }
  end

  def voir(medias:)
    avec_immich(medias: medias) { get project_worksite_photos_path(@design) }
    assert_response :success
  end

  # ── Le tiroir nomme ce qui manque ─────────────────────────────────────────

  test "le tiroir NOMME les photos sans position au lieu de les laisser disparaître" do
    voir(medias: [ geolocalisee("gps-1"), media("sans-1"), media("sans-2") ])

    assert_select "[data-testid=unplaced-title]", text: I18n.t("conceptio.worksite.unplaced_title", count: 2)
    assert_select "[data-testid=place-sans-1]", 1, "la photo sans position doit porter le geste qui la place"
    assert_select "[data-testid=place-sans-2]", 1
    assert_select "[data-testid=place-gps-1]", 0, "une photo géolocalisée n'a rien à faire dans le tiroir"
  end

  test "une photo posée QUITTE le tiroir — sans quoi le compte ne baisserait jamais" do
    @scene.place_media!(asset_id: "sans-1", x: 0.4, y: 0.6)
    voir(medias: [ media("sans-1"), media("sans-2") ])

    assert_select "[data-testid=unplaced-title]", text: I18n.t("conceptio.worksite.unplaced_title", count: 1)
    assert_select "[data-testid=placed-title]", text: I18n.t("conceptio.worksite.placed_title", count: 1)
    assert_select "[data-testid=place-sans-1]", 0
  end

  test "sans scène calée, le tiroir le DIT au lieu d'offrir un geste qui ne peut pas aboutir" do
    @scene.update!(width_m: nil, height_m: nil)
    voir(medias: [ media("sans-1") ])

    assert_select "[data-testid=unplaced-block]", text: /#{Regexp.escape(I18n.t('conceptio.worksite.unplaced_hint_uncalibrated'))}/
    assert_select "[data-testid=place-sans-1][disabled]", 1
  end

  # ── La position vit côté Terranova ────────────────────────────────────────

  test "une photo sans coordonnées se pose sur le plan, et la position vit sur la SCÈNE" do
    patch project_worksite_photos_path(@design),
          params: { place_asset_id: "sans-1", x: "0.25", y: "0.75" }
    assert_response :see_other

    assert_equal({ "x" => 0.25, "y" => 0.75 }, @scene.reload.album_position_for("sans-1"),
                 "la position est écrite dans Terranova, clée par l'identifiant Immich")

    voir(medias: [ media("sans-1") ])
    assert_select "[data-testid=pin-sans-1]", 1, "la photo déposée porte désormais une épingle"
  end

  test "une position hors de la scène est BORNÉE, jamais acceptée telle quelle" do
    patch project_worksite_photos_path(@design),
          params: { place_asset_id: "sans-1", x: "1.4", y: "-0.2" }

    assert_equal({ "x" => 1.0, "y" => 0.0 }, @scene.reload.album_position_for("sans-1"))
  end

  test "une photo posée sans une seule photo géolocalisée s'affiche quand même" do
    # Le piège : la projection GPS part du CENTRE de l'album, qui n'existe pas
    # sans point GPS. Une épingle posée à la main n'en dépend pas — sinon le
    # geste serait mort exactement là où il sert le plus.
    @scene.place_media!(asset_id: "sans-1", x: 0.3, y: 0.3)
    voir(medias: [ media("sans-1"), media("sans-2") ])

    assert_select "[data-testid=pin-sans-1] polygon", 1
  end

  test "la visionneuse connaît la photo posée, sinon son épingle ouvrirait une autre photo" do
    @scene.place_media!(asset_id: "sans-1", x: 0.3, y: 0.3)
    voir(medias: [ geolocalisee("gps-1"), media("sans-1") ])

    ids = JSON.parse(css_select("#worksite-media").first["data-medias"]).map { |m| m["id"] }
    assert_includes ids, "sans-1"
  end

  # ── LE CŒUR DE LA PROBE : la position survit au « Rafraîchir » ────────────

  test "une photo relue au « Rafraîchir » RETROUVE la position qu'on lui a donnée" do
    patch project_worksite_photos_path(@design),
          params: { place_asset_id: "sans-1", x: "0.25", y: "0.75" }
    fraicheur_avant = @scene.reload.album_synced_at

    # « Rafraîchir » : le PATCH nu, celui du menu ··· . Il relit l'album — les
    # objets `Media` de tout à l'heure n'existent plus, ceux d'après sont neufs.
    travel 1.minute do
      patch project_worksite_photos_path(@design)
    end
    assert_operator @scene.reload.album_synced_at, :>, fraicheur_avant,
                    "le décor doit vraiment avoir relu l'album, sinon la probe ne prouve rien"

    voir(medias: [ media("sans-1"), media("sans-2") ])
    assert_select "[data-testid=pin-sans-1]", 1, "la position doit survivre à la relecture de l'album"
    assert_equal({ "x" => 0.25, "y" => 0.75 }, @scene.reload.album_position_for("sans-1"))
  end

  test "le détachement de l'album rend l'album, pas le travail de placement" do
    @scene.place_media!(asset_id: "sans-1", x: 0.25, y: 0.75)
    patch project_worksite_photos_path(@design), params: { detach: "1" }

    assert_nil @scene.reload.album_id
    assert_equal({ "x" => 0.25, "y" => 0.75 }, @scene.album_position_for("sans-1"),
                 "un album re-rattaché retrouve ce qu'on avait posé à la main")
  end

  # ── Distinguer, et retirer ────────────────────────────────────────────────

  test "une position posée à la main NE RESSEMBLE PAS à une position GPS" do
    @scene.place_media!(asset_id: "sans-1", x: 0.3, y: 0.3)
    voir(medias: [ geolocalisee("gps-1"), media("sans-1") ])

    # La FORME d'abord : un losange contre un disque. C'est le signe qui tient
    # sans la couleur — donc en noir et blanc, et pour un œil qui les confond.
    assert_select "[data-testid=pin-gps-1] circle", 1
    assert_select "[data-testid=pin-gps-1] polygon", 0
    assert_select "[data-testid=pin-sans-1] polygon", 1
    assert_select "[data-testid=pin-sans-1] circle", 0

    manuelle = css_select("[data-testid=pin-sans-1] polygon").first
    gps = css_select("[data-testid=pin-gps-1] circle").first
    assert_equal "var(--color-humus-400)", manuelle["fill"]
    assert_not_equal gps["fill"], manuelle["fill"], "la couleur non plus ne doit pas être la même"
    assert_equal "4 3", manuelle["stroke-dasharray"], "le trait pointillé dit « affirmé », pas « mesuré »"
    assert_nil gps["stroke-dasharray"]

    # Et la légende NOMME la différence : une distinction qu'il faut deviner
    # n'en est pas une.
    assert_select "[data-testid=pin-legend]", text: /#{Regexp.escape(I18n.t('conceptio.worksite.legend_manual'))}/
  end

  test "sans aucune position manuelle, la légende ne s'invite pas" do
    voir(medias: [ geolocalisee("gps-1") ])
    assert_select "[data-testid=pin-legend]", 0
  end

  test "une position posée se RETIRE, et la photo retourne dans le tiroir" do
    @scene.place_media!(asset_id: "sans-1", x: 0.25, y: 0.75)
    voir(medias: [ media("sans-1") ])
    assert_select "[data-testid=unplace-sans-1]", 1, "le retrait doit être offert là où la position se lit"

    patch project_worksite_photos_path(@design), params: { unplace_asset_id: "sans-1" }
    assert_response :see_other
    assert_nil @scene.reload.album_position_for("sans-1")

    voir(medias: [ media("sans-1") ])
    assert_select "[data-testid=pin-sans-1]", 0
    assert_select "[data-testid=place-sans-1]", 1
  end

  test "une position affirmée bat la position devinée par le téléphone" do
    @scene.place_media!(asset_id: "gps-1", x: 0.1, y: 0.9)
    voir(medias: [ geolocalisee("gps-1") ])

    assert_select "[data-testid=pin-gps-1] polygon", 1, "on corrige un GPS faux, on ne double pas son épingle"
    assert_select "[data-testid=pin-gps-1] circle", 0
  end

  test "le calage du calque GPS ne déplace pas ce qu'on a posé à la main" do
    # Les deux corrections sont indépendantes parce que les deux erreurs le
    # sont : le décalage rattrape la dérive d'un téléphone, la main ne dérive
    # pas.
    @scene.place_media!(asset_id: "sans-1", x: 0.25, y: 0.75)
    patch project_worksite_photos_path(@design), params: { dx_m: "8", dy_m: "4" }

    assert_equal({ "x" => 0.25, "y" => 0.75 }, @scene.reload.album_position_for("sans-1"))
    assert_equal({ "x" => 8.0, "y" => 4.0 }, @scene.album_offset)
  end

  # ── L'INVARIANTE, mesurée sur la source ───────────────────────────────────
  #
  # « Aucune écriture vers Immich, à toutes les phases » (décision Michael du
  # 2026-09-02). Le banc voisin garde le CLIENT ; celui-ci garde le chemin neuf :
  # poser une position n'ouvre aucune route vers Immich.
  test "poser une position n'écrit rien vers Immich" do
    sources = {
      "app/models/concept.rb" => %w[place_media! unplace_media!],
      "app/controllers/projects/worksite_photos_controller.rb" => %w[place_asset_id],
      "app/javascript/controllers/worksite_placement_controller.js" => %w[place]
    }
    sources.each do |chemin, temoins|
      source = File.read(Rails.root.join(chemin))
      temoins.each { |t| assert_includes source, t, "#{chemin} doit bien porter le geste de placement" }
      assert_no_match(/ImmichClient\.new[^\n]*\.(post|put|patch|delete)/, source, chemin)
    end

    # Le contrôleur de placement ne connaît même pas Immich : il remplit un
    # formulaire Terranova, et c'est tout.
    js = File.read(Rails.root.join("app/javascript/controllers/worksite_placement_controller.js"))
    assert_no_match(/fetch\(|XMLHttpRequest|photos\.semisto|immich/i, js.gsub(/^\s*\/\/.*$/, ""),
                    "le dépôt passe par le formulaire Terranova, jamais par un appel sortant")
  end
end
