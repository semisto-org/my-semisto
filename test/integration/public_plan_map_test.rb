require "test_helper"

# ISC-1386→1393 (#1326) — LA CARTE PUBLIQUE PAR LES ROUTES.
#
# Ce fichier porte surtout les tests de REFUS : ce qui sort de
# l'authentification est ce qu'il faut attaquer, pas seulement ce qu'il faut
# faire marcher. Un plan non publié, une version retirée, un membre, un prix —
# chacun a son test qui tente l'accès et vérifie qu'il échoue.
class PublicPlanMapTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt de Beauvechain", kind: "design",
                              creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 30), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    # Un plan minuscule mais complet : une palette (avec un PRIX, exprès), un
    # patch, deux plants — dont deux sous le même numéro.
    @species = Plant::Species.create!(latin_name: "Tilia cordata", common_names_fr: "Tilleul à petites feuilles",
                                      description: "Un grand arbre de la canopée, mellifère et comestible en jeunes feuilles.",
                                      edible_rating: 3)
    @palette_item = PaletteItem.new(name: "Tilia cordata", common_name: "Tilleul à petites feuilles",
                                    strata: "canopy", quantity: 2, unit_price_cents: 4200,
                                    harvest_months: [ 6, 7 ], species_id: @species.id)
    palette_root = @design.install_tool!(kind: "palette", name: "Palette", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: palette_root,
                       recordable: @palette_item, title: "Tilleul")
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                recordable: Patch.new(name: "Verger nord", color: "#5b5781",
                                                      vertices: [ [ 0.1, 0.1 ], [ 0.5, 0.1 ], [ 0.5, 0.5 ] ]),
                                title: "Verger nord")
    Recording.compose!(bucket: @design, creator: @user, parent: @patch,
                       recordable: PlantMarker.new(x: 0.25, y: 0.25, number: 12,
                                                   palette_item_id: @palette_item.id), title: nil)
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: PlantMarker.new(x: 0.7, y: 0.6, number: 12,
                                                   palette_item_id: @palette_item.id), title: nil)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── PUBLIER ──────────────────────────────────────────────────────────────

  test "la timeline propose « Publier » sur les versions NOMMÉES seulement" do
    nommee = version!(kind: "named", title: "V1 — avant plantation")
    auto = version!(kind: "auto", title: "Avant restauration")

    get conception_versions_path(design_id: @design.id)
    assert_response :success
    assert_select "[data-testid=version-publish-#{nommee.id}]"
    assert_select "[data-testid=version-publish-#{auto.id}]", false,
                  "un enregistrement automatique n'est pas un état qu'on publie"
  end

  test "le panneau s'ouvre pré-rempli, et un LECTEUR n'y entre pas" do
    version = version!(kind: "named", title: "V1")

    get new_conception_publication_path(design_id: @design.id, version_id: version.id)
    assert_response :success
    assert_select "[data-testid=publication-panel]"
    assert_select "[data-testid=publication-slug][value=?]", "jardin-foret-de-beauvechain"
    assert_select "[data-testid=publication-use-view]"

    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    get new_conception_publication_path(design_id: @design.id, version_id: version.id)
    assert_response :redirect, "un lecteur ne voit pas le formulaire qui publie"
  end

  test "un slug RÉSERVÉ revient dans le panneau en 422, sans rien publier" do
    version = version!(kind: "named", title: "V1")
    params = publication_params(version)
    params[:plan_publication][:slug] = "api"

    assert_no_difference -> { PlanPublication.count } do
      post conception_publication_path, params: params
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=publication-errors]"
  end

  test "publier crée un recording, pose l'événement et sert la carte" do
    version = version!(kind: "named", title: "V1")

    assert_difference -> { PlanPublication.count }, 1 do
      post conception_publication_path, params: publication_params(version)
    end
    publication = PlanPublication.last
    assert_equal "jardin-foret-de-beauvechain", publication.slug
    assert publication.active?
    assert_equal @scene.id, publication.recording.parent_id
    assert Event.exists?(target: publication.recording, action: "published")

    reset!
    get "/plans/#{publication.slug}"
    assert_response :success
    assert_select "[data-testid=plan-title]", text: /Beauvechain/
    assert_select "[data-testid=plan-marker-12]"
  end

  test "un LECTEUR ne publie pas" do
    version = version!(kind: "named", title: "V1")
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    assert_no_difference -> { PlanPublication.count } do
      post conception_publication_path, params: publication_params(version)
    end
  end

  test "quelqu'un d'un autre hub ne voit pas le design — 404, jamais 403" do
    version = version!(kind: "named", title: "V1")
    etranger = users(:two)
    Membership.find_or_create_by!(user: etranger, hub: hubs(:catalunya)).update!(role: "admin")
    reset!
    sign_in_as etranger
    post switch_hub_path(hubs(:catalunya))

    assert_no_difference -> { PlanPublication.count } do
      post conception_publication_path, params: publication_params(version)
    end
    assert_response :not_found
  end

  # ── CE QUE LE PUBLIC VOIT, ET SURTOUT CE QU'IL NE VOIT PAS ───────────────

  test "la carte ne porte AUCUNE donnée de personne ni AUCUN prix" do
    publication = publish!

    reset!
    get "/plans/#{publication.slug}"
    assert_response :success
    assert_not_includes response.body, @user.display_name
    assert_not_includes response.body, @user.email_address
    assert_not_includes response.body, "4200"
    assert_not_includes response.body, "42,00"
    assert_not_includes response.body, "unit_price"
  end

  test "la carte peint chaque plant à la couleur de sa STRATE, et compte juste" do
    publication = publish!

    reset!
    get "/plans/#{publication.slug}"
    assert_select "[data-testid=plan-marker-12] circle.fill-strata-canopy"
    assert_select "[data-testid=plan-counter]", text: /2 plants · 1 espèce\z/
    assert_select "[data-testid=plan-legend-canopy]"
    assert_select "[data-testid=plan-list] li", 2
  end

  test "la fiche d'un plant s'ouvre, dit l'espèce et signale le numéro dupliqué" do
    publication = publish!

    reset!
    get "/plans/#{publication.slug}/plants/12"
    assert_response :success
    assert_select "[data-testid=plant-name]", text: /Tilleul/
    assert_select "[data-testid=plant-latin]", text: "Tilia cordata"
    assert_select "[data-testid=plant-description]", text: /mellifère/
    assert_select "[data-testid=plant-duplicates]", text: /2 plants portent ce numéro/
    assert_select "[data-testid=plant-harvest] [aria-label]" do |strip|
      assert_equal "juin, juillet", strip.first["aria-label"],
                   "les mois du plan sont des ENTIERS ; les rendre comme des clés d'espèce donne une bande vide"
    end
  end

  test "un numéro qui n'existe pas dans le snapshot est un 404" do
    publication = publish!
    reset!
    get "/plans/#{publication.slug}/plants/999"
    assert_response :not_found
  end

  # ── LES REFUS ────────────────────────────────────────────────────────────

  test "un plan NON publié n'est atteignable par aucune adresse" do
    version!(kind: "named", title: "V1")
    reset!
    get "/plans/jardin-foret-de-beauvechain"
    assert_response :not_found
  end

  test "dépublier éteint l'adresse — 410, pas 404" do
    publication = publish!

    delete conception_publication_path, params: { design_id: @design.id }
    assert_response :see_other
    assert_not publication.reload.active?

    reset!
    get "/plans/#{publication.slug}"
    assert_response :gone
    assert_select "[data-testid=plan-gone]"
  end

  test "mettre la publication à la CORBEILLE éteint aussi l'adresse" do
    publication = publish!
    publication.recording.trash!

    reset!
    get "/plans/#{publication.slug}"
    assert_response :gone, "un geste de corbeille doit sortir la carte du web, pas la laisser en ligne"
  end

  test "l'ancienne adresse redirige 301 vers la nouvelle" do
    publication = publish!
    patch conception_publication_path, params: {
      design_id: @design.id, plan_publication: { slug: "le-jardin-de-mamie", title: "Le jardin" }
    }
    assert_equal "le-jardin-de-mamie", publication.reload.slug

    reset!
    get "/plans/jardin-foret-de-beauvechain"
    assert_response :moved_permanently
    assert_equal "/plans/le-jardin-de-mamie", response.location.sub(%r{\Ahttps?://[^/]+}, "")
  end

  test "la même carte répond sur l'hôte dédié" do
    publication = publish!
    reset!
    host! "design.example.test"
    get "/#{publication.slug}"
    assert_response :success
    assert_select "[data-testid=plan-marker-12]"
  end

  # ── ISC-1393 — LE PLAN VIVANT NE FUIT PAS ────────────────────────────────

  test "modifier le plan APRÈS publication ne change pas la carte" do
    publication = publish!

    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: PlantMarker.new(x: 0.9, y: 0.9, number: 99,
                                                   species_name: "Secret Maison"), title: nil)

    reset!
    get "/plans/#{publication.slug}"
    assert_response :success
    assert_not_includes response.body, "Secret Maison"
    assert_select "[data-testid=plan-marker-99]", false, "ce qui est publié est FIGÉ"
  end

  test "republier la version suivante, elle, change la carte — et garde l'adresse" do
    publication = publish!
    slug = publication.slug

    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: PlantMarker.new(x: 0.9, y: 0.9, number: 99,
                                                   palette_item_id: @palette_item.id), title: nil)
    v2 = version!(kind: "named", title: "V2")
    post conception_publication_path, params: publication_params(v2)

    assert_equal slug, publication.reload.slug, "republier ne change JAMAIS l'adresse"
    assert_equal 1, PlanPublication.count

    reset!
    get "/plans/#{slug}"
    assert_select "[data-testid=plan-marker-99]"
  end

  # ── ISC-1388/1389 — cache, SEO ───────────────────────────────────────────

  test "la carte s'annonce cachable et indexable, avec son canonical" do
    publication = publish!
    reset!
    get "/plans/#{publication.slug}"
    assert_match(/public/, response.headers["Cache-Control"].to_s)
    assert_match(/max-age=300/, response.headers["Cache-Control"].to_s)
    assert_includes response.body, "index,follow"
    assert_includes response.body, "rel=\"canonical\""
    assert_includes response.body, "https://design.semisto.org/#{publication.slug}"
  end

  # ── ISC-1394 — le pont depuis l'éditeur ──────────────────────────────────

  test "le chrome de l'éditeur dit « Publier », puis « Publié » avec le lien" do
    get project_conception_editor_path(@design)
    assert_response :success
    assert_select "[data-testid=editor-publish]"
    assert_select "[data-testid=editor-published]", false

    publication = publish!

    get project_conception_editor_path(@design)
    assert_select "[data-testid=editor-published][href=?]", publication.public_url
    assert_select "[data-testid=editor-publish]", false
  end

  # ── ISC-1392 — l'API ─────────────────────────────────────────────────────

  test "on publie par l'API, et ses refus sont ceux du modèle" do
    version = version!(kind: "named", title: "V1")
    token = ApiToken.create!(user: @user, hub: @hub, name: "cli")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    assert_difference -> { PlanPublication.count }, 1 do
      post "/api/v1/recordings", headers: auth, as: :json, params: {
        project_id: @design.id, parent_id: @scene.id, type: "PlanPublication",
        title: "Carte publique", design_version_id: version.id, slug: "par-le-cli"
      }
    end
    assert_response :created

    # ── LA TENTATIVE QUI COMPTE : publier la version d'un AUTRE projet sous
    # un slug qu'on choisit. Le bucket est autorisé, la version ne l'est pas —
    # c'est exactement la forme que prendrait une fuite inter-hubs ici.
    autre_hub = hubs(:catalunya)
    autre_design = Project.create!(hub: autre_hub, name: "Chantier voisin", kind: "design",
                                   creator: @user, access: "all_access")
    autre_scene = Recording.compose!(bucket: autre_design, creator: @user,
                                     recordable: Concept.new(width_m: 5, height_m: 5), title: "Concept")
    autre_version = Recording.compose!(bucket: autre_design, creator: @user, parent: autre_scene,
                                       recordable: DesignVersion.new(kind: "named", snapshot: { "secret" => "voisin" }, metrics: {}),
                                       title: "V1 voisine")

    assert_no_difference -> { PlanPublication.count } do
      post "/api/v1/recordings", headers: auth, as: :json, params: {
        project_id: @design.id, parent_id: @scene.id, type: "PlanPublication",
        title: "Vol de plan", design_version_id: autre_version.id, slug: "le-plan-du-voisin"
      }
    end
    assert_response :unprocessable_entity

    # Le slug est unique : une seconde publication au même slug repart en 422.
    post "/api/v1/recordings", headers: auth, as: :json, params: {
      project_id: @design.id, parent_id: @scene.id, type: "PlanPublication",
      title: "Doublon", design_version_id: version.id, slug: "par-le-cli"
    }
    assert_response :unprocessable_entity
  end

  private

  def version!(kind:, title:)
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: DesignVersion.new(kind: kind, **DesignVersion.capture(@scene)),
                       title: title)
  end

  def publication_params(version)
    { design_id: @design.id, version_id: version.id,
      plan_publication: { title: @design.name, intro: "", show_patches: "1", show_background: "1",
                          camera_x: 0, camera_y: 0, camera_s: 1 } }
  end

  def publish!
    version = version!(kind: "named", title: "V1")
    post conception_publication_path, params: publication_params(version)
    PlanPublication.order(:id).last
  end
end
