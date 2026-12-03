require "test_helper"

# #1192 (ISC-1209→1217) — « LA VISIBILITÉ DES CALQUES SE REMET PAR DÉFAUT ».
#
# Michael, 2026-09-10 : « Sur l'outil de conception, quand la page est rechargée,
# la visibilité des calques se remet par défaut. J'ai besoin que le
# masquage/visibilité et opacité des calques soient conservés en considérant que
# chaque utilisateur a ses préférences. Ces réglages sont donc user scoped. »
#
# Deux défauts distincts vivaient derrière cette phrase, et le second n'est pas
# celui qu'on croit :
#
#   1. les cinq calques de dessin (WASPA) n'étaient persistés NULLE PART —
#      `toggleLayer` posait un `style.display` dans le DOM et repartait ;
#   2. les calques WalOnMap se souvenaient, mais du NAVIGATEUR : l'iPad du
#      terrain et le poste du bureau avaient chacun leur réglage, une navigation
#      privée n'en gardait aucun, et deux personnes sur le même poste héritaient
#      l'une de l'autre.
#
# ── POURQUOI CE BANC PASSE PAR LE HTML SERVI, ET PAS PAR CAPYBARA ────────────
#
# Un clic Capybara suivi d'un `assert_selector` prouve que le JavaScript a
# tourné — pas que l'état a SURVÉCU. Le test qui compte redemande la page au nom
# de l'utilisateur et lit le `display:none` dans le HTML rendu. C'est aussi ce
# qu'exige ISC-1214 : l'état arrive peint par le serveur, il n'y a plus d'`apply()`
# au montage à corriger après coup, donc plus de clignotement sur une scène lourde.
class ConceptioLayerPreferencesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @designer = users(:one)
    @autre = users(:two)
    Membership.find_or_create_by!(user: @designer, hub: @hub).update!(role: "admin")
    Membership.find_or_create_by!(user: @autre, hub: @hub).update_column(:role, "member")

    @design = Project.create!(hub: @hub, name: "Beauvechain", kind: "design",
                              creator: @designer, access: "invite_only")
    @design.project_memberships.find_or_create_by!(user: @autre)
    @concept = @design.install_tool!(kind: "plan", creator: @designer).root_recording
    # Ancrée : sans emprise géo, aucun calque WalOnMap n'est rendu et la moitié
    # du banc ne dirait rien.
    @concept.recordable.update!(width_m: 40, height_m: 22.5,
                                calibration: { "px_per_m" => 40 },
                                geo: { "anchor" => { "x" => 190_000, "y" => 107_500 },
                                       "grid" => [ [ 100.0, 101.0 ], [ 102.0, 103.0 ] ] })
    @croquis = Recording.compose!(bucket: @design, creator: @designer, parent: @concept,
                                  recordable: SketchLayer.new(name: "Relevé", strokes: []),
                                  title: "Relevé")
  end

  # ── ISC-1206/1207 — les deux calques demandés entrent au catalogue ─────────

  test "cadastre et zones inondées 2021 entrent au catalogue à leur place d'empilement" do
    cles = WalOnMapLayers::CATALOGUE.map(&:key)

    assert_equal "cadastre", cles[cles.index("picc") + 1],
      "un tracé de lignes se pose juste après le PICC, au-dessus des aplats thématiques"
    assert_operator cles.index("cadastre"), :<, cles.index("topo"),
      "et sous les courbes de niveau, qui restent au-dessus de tout"
    assert_equal "flood_2021", cles[cles.index("flood") + 1],
      "l'aléa et l'événement réel se lisent l'un contre l'autre"

    assert_equal "Plan parcellaire cadastral", WalOnMapLayers.find("cadastre").label
    assert_equal "Zones inondées (juillet 2021)", WalOnMapLayers.find("flood_2021").label
    assert_predicate WalOnMapLayers.find("cadastre").hint, :present?
    assert_predicate WalOnMapLayers.find("flood_2021").hint, :present?
  end

  # ── ISC-1208 — le `dpi` est GELÉ, parce qu'il est ce qui fait dessiner ─────

  test "les deux nouveaux calques portent leur service exact ET le dpi qui les fait dessiner" do
    cadastre = WalOnMapClient.image_url("cadastre", xmin: 190_000, ymin: 107_500, xmax: 190_400, ymax: 107_725)
    inondees = WalOnMapClient.image_url("flood_2021", xmin: 251_500, ymin: 141_200, xmax: 251_560, ymax: 141_234)

    assert_includes cadastre, "/PLAN_REGLEMENT/CADMAP_PARCELLES/MapServer/export"
    assert_includes inondees, "/EAU/ZONES_INONDEES/MapServer/export"
    # Mesuré le 2026-09-10 sur une scène de jardin de 60 m : 96 dpi → 0 pixel
    # dessiné, 192 dpi → 52 % de pixels dessinés. Quatre des sept sous-couches
    # des zones inondées portent `maxScale: 250` et disparaissent en dessous.
    assert_includes inondees, "dpi=192",
      "sans dpi, les zones inondées rendent une image VIDE à l'échelle d'un jardin"
    assert_includes cadastre, "dpi=192",
      "sans dpi, les traits et les numéros de parcelle sont illisibles une fois remis dans le viewport"
  end

  # ── ISC-1209 — ils arrivent sans geste dans l'écran de réglages ────────────

  test "un hub déjà réglé reçoit les deux clés à zéro, ses opacités inchangées" do
    WalOnMapLayers.store!(@hub, { "ortho" => 100, "soils" => 45, "topo" => 100 })

    WalOnMapLayers.backfill_stored!(%w[cadastre flood_2021])

    regle = WalOnMapLayers.stored(@hub.reload)
    assert_equal 0, regle["cadastre"]
    assert_equal 0, regle["flood_2021"]
    assert_equal({ "ortho" => 100, "soils" => 45, "topo" => 100 }, regle.except("cadastre", "flood_2021"),
                 "les neuf opacités du hub ne bougent pas d'un point")
  end

  test "un hub sans réglage garde DEFAULT, et une passe rejouée ne remet rien à zéro" do
    assert_equal WalOnMapLayers::DEFAULT.keys, WalOnMapLayers.stored(@hub).keys

    WalOnMapLayers.backfill_stored!(%w[cadastre flood_2021])
    assert_equal WalOnMapLayers::DEFAULT.keys, WalOnMapLayers.stored(@hub.reload).keys,
      "un hub qui n'a rien paramétré continue de voir exactement ce qu'il voyait hier"

    WalOnMapLayers.store!(@hub, { "ortho" => 100, "cadastre" => 70 })
    WalOnMapLayers.backfill_stored!(%w[cadastre flood_2021])
    assert_equal 70, WalOnMapLayers.stored(@hub.reload)["cadastre"],
      "une opacité déjà posée gagne — la passe ajoute, elle n'écrase pas"
  end

  # ── ISC-1210/1211 — LE CRITÈRE QUI COMPTE : les yeux WASPA survivent ──────

  test "masquer Plantes, recharger : Plantes est toujours masqué" do
    connecter(@designer)

    masquer!(waspa: { "plants" => { "hidden" => true } })
    assert_response :no_content

    get project_conception_editor_path(@design)
    assert_response :success
    assert_select '[data-layer="plants"][style*="display:none"]',
      message: "l'état arrive RENDU par le serveur — pas corrigé par un apply() au montage (ISC-1214)"
    assert_select '[data-testid="layer-eye-plants"].text-loam-300',
      message: "et l'œil du rail est déjà fermé, sans clignotement"
    assert_select '[data-layer="water"][style*="display:none"]', count: 0,
      message: "les autres calques ne bougent pas"
  end

  test "le cadenas survit au rechargement de la même façon" do
    connecter(@designer)

    masquer!(waspa: { "structures" => { "locked" => true } })

    get project_conception_editor_path(@design)
    assert_select '[data-layer="structures"][style*="pointer-events:none"]'
    assert_select '[data-testid="layer-lock-structures"].text-amber-600'
  end

  # ── ISC-1212 — les calques WalOnMap suivent l'UTILISATEUR ──────────────────

  test "l'opacité d'un calque WalOnMap est celle de l'utilisateur, posée par-dessus celle du hub" do
    WalOnMapLayers.store!(@hub, { "ortho" => 100, "soils" => 60 })
    connecter(@designer)

    masquer!(geo: { "soils" => { "v" => 0, "last" => 60 } })

    get project_conception_editor_path(@design)
    assert_select '[data-geo-image="soils"][style*="opacity: 0.0"]'
    assert_select '[data-geo-image="ortho"][style*="opacity: 1.0"]',
      message: "le réglage du hub continue de valoir pour ce que l'utilisateur n'a pas touché"

    # Et le hub n'a pas bougé : la préférence se pose PAR-DESSUS, elle ne le remplace pas.
    assert_equal 60, WalOnMapLayers.stored(@hub.reload)["soils"]
  end

  test "le réglage suit l'utilisateur d'un navigateur à l'autre — il ne vit plus dans le navigateur" do
    connecter(@designer)
    masquer!(waspa: { "animals" => { "hidden" => true } })

    # Autre « navigateur » : nouvelle session, aucun localStorage en jeu.
    sign_out
    connecter(@designer)

    get project_conception_editor_path(@design)
    assert_select '[data-layer="animals"][style*="display:none"]'
  end

  # ── ISC-1213 — les croquis suivent la même règle, une seule mécanique ─────

  test "l'œil d'un calque de croquis et le calque actif se rangent au même endroit" do
    connecter(@designer)

    masquer!(sketch: { "eyes" => { @croquis.id.to_s => 0 }, "active" => @croquis.id.to_s })

    get project_conception_editor_path(@design)
    assert_select "[data-sketch-layer=\"#{@croquis.id}\"][style*=\"display:none\"]"
    assert_select "[data-testid=\"sketch-eye-#{@croquis.id}\"].text-loam-300"

    rangees = @designer.reload.view_preference("conceptio:layers:#{@design.id}")
    assert_equal %w[sketch], rangees.keys,
      "une seule clé de préférences pour tout l'éditeur — pas une par famille de calques"
    assert_equal @croquis.id.to_s, rangees.dig("sketch", "active")
  end

  test "les trois familles cohabitent dans une seule préférence" do
    connecter(@designer)

    masquer!(waspa: { "plants" => { "hidden" => true } })
    masquer!(geo: { "soils" => { "v" => 0 } })
    masquer!(sketch: { "eyes" => { @croquis.id.to_s => 0 } })

    rangees = @designer.reload.view_preference("conceptio:layers:#{@design.id}")
    assert_equal %w[geo sketch waspa], rangees.keys.sort
    assert_equal true, rangees.dig("waspa", "plants", "hidden"),
      "un delta n'efface pas les deux autres familles : la fusion est en profondeur"
  end

  # ── ISC-1215 — personne ne change la vue de personne ──────────────────────

  test "A masque Plantes, B ne voit rien changer" do
    connecter(@designer)
    masquer!(waspa: { "plants" => { "hidden" => true } })

    sign_out
    connecter(@autre)
    get project_conception_editor_path(@design)

    assert_response :success
    assert_select '[data-layer="plants"][style*="display:none"]', count: 0,
      message: "la vue de A n'a pas déteint sur celle de B"
    assert_nil @autre.reload.view_preference("conceptio:layers:#{@design.id}")
  end

  test "un LECTEUR a droit à ses préférences — écrire sa vue n'est pas écrire la conception" do
    connecter(@autre)
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    # Le piège de l'issue : une garde `ensure_editor!` posée par réflexe
    # refuserait ceci, et laisserait au lecteur un éditeur dont les yeux sautent.
    masquer!(waspa: { "plants" => { "hidden" => true } })
    assert_response :no_content

    get project_conception_editor_path(@design)
    assert_select '[data-layer="plants"][style*="display:none"]'

    # Ce qui reste refusé au lecteur : l'écriture de CONCEPTION.
    assert_no_difference -> { Patch.count } do
      post conception_patches_path, params: { concept_id: @concept.id,
                                             patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
    assert_equal I18n.t("conceptio.editor.roles.read_only"), flash[:alert]
  end

  test "un utilisateur d'un autre hub reçoit 404, jamais un refus" do
    connecter(@designer, hub: hubs(:catalunya))

    masquer!(waspa: { "plants" => { "hidden" => true } })

    assert_response :not_found, "un refus confirmerait l'existence du design"
    assert_nil @designer.reload.view_preference("conceptio:layers:#{@design.id}")
  end

  test "un non-membre sans grant reçoit 404" do
    etranger = User.create!(email_address: "etranger-calques@exemple.be", password: "password",
                            full_name: "Édouard Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    connecter(etranger)

    masquer!(waspa: { "plants" => { "hidden" => true } })

    assert_response :not_found
  end

  # ── Le client n'est pas une source de vérité ──────────────────────────────

  test "une clé inconnue est ignorée et une opacité est bornée" do
    connecter(@designer)

    masquer!(waspa: { "chimeres" => { "hidden" => true } },
             geo: { "soils" => { "v" => 540 }, "licorne" => { "v" => 50 } },
             sketch: { "color" => "javascript:alert(1)", "size" => 9_000, "eyes" => { "moi" => 0 } })

    rangees = @designer.reload.view_preference("conceptio:layers:#{@design.id}")
    assert_equal({ "soils" => { "v" => 100 } }, rangees["geo"],
                 "le catalogue fait foi pour les clés, 0..100 pour les valeurs")
    assert_nil rangees["waspa"], "aucun calque WASPA nommé « chimeres »"
    assert_nil rangees["sketch"], "ni couleur hors palette, ni taille inventée, ni id qui n'en est pas un"
  end

  test "deux écritures concurrentes ne se perdent pas l'une l'autre" do
    # `update_column` fait un lire-modifier-écrire : sans le verrou de ligne de
    # `merge_view_preference!`, la seconde écriture effacerait la première.
    cle = "conceptio:layers:#{@design.id}"
    @designer.merge_view_preference!(cle, { "waspa" => { "plants" => { "hidden" => true } } })
    @designer.merge_view_preference!(cle, { "geo" => { "soils" => { "v" => 0 } } })

    rangees = @designer.reload.view_preference(cle)
    assert_equal true, rangees.dig("waspa", "plants", "hidden")
    assert_equal 0, rangees.dig("geo", "soils", "v")
  end

  test "une préférence de design ne déborde pas sur un autre design" do
    connecter(@designer)
    masquer!(waspa: { "plants" => { "hidden" => true } })

    autre_design = Project.create!(hub: @hub, name: "Les Griants", kind: "design",
                                   creator: @designer, access: "all_access")
    autre_concept = autre_design.install_tool!(kind: "plan", creator: @designer).root_recording
    autre_concept.recordable.update!(width_m: 40, height_m: 22.5, calibration: { "px_per_m" => 40 })

    get project_conception_editor_path(autre_design)
    assert_select '[data-layer="plants"][style*="display:none"]', count: 0,
      message: "la clé porte son design : `conceptio:layers:<design_id>`"
  end

  # ── #1322 (ISC-1402→1405) — LE RAIL GAUCHE SE REPLIE, ET IL ARRIVE REPLIÉ ──
  #
  # Michael, 2026-09-19 : « La colonne à gauche avec les calques et la palette
  # doit pouvoir être masquée par l'utilisateur, pour que l'écran soit disponible
  # dans toute sa largeur pour l'outil de plan. » C'est un réglage de VUE, propre
  # à une personne et à un chantier : il entre dans ce rangement-ci, sous `ui`,
  # plutôt que d'ouvrir un second magasin — et il hérite de tout ce que celui-ci
  # sait déjà faire, sanitisation et rendu serveur compris.

  test "sanitize ne garde du rail que les deux états qui existent" do
    assert_equal({ "ui" => { "rail" => "collapsed" } },
                 ConceptioLayerPreferences.sanitize({ "ui" => { "rail" => "collapsed" } }))
    assert_equal({ "ui" => { "rail" => "open" } },
                 ConceptioLayerPreferences.sanitize({ "ui" => { "rail" => "open" } }))

    assert_empty ConceptioLayerPreferences.sanitize({ "ui" => { "rail" => "banane" } }),
      "le client n'est pas une source de vérité : un état inventé ne s'écrit pas"
    assert_empty ConceptioLayerPreferences.sanitize({ "ui" => { "largeur" => 900 } }),
      "ni une clé que le catalogue ne connaît pas"
    assert_empty ConceptioLayerPreferences.sanitize({ "ui" => "collapsed" })
  end

  test "rail_collapsed? ne dit oui que sur `collapsed`" do
    assert_predicate ConceptioLayerPreferences.new({ "ui" => { "rail" => "collapsed" } }), :rail_collapsed?
    assert_not_predicate ConceptioLayerPreferences.new({ "ui" => { "rail" => "open" } }), :rail_collapsed?
    assert_not_predicate ConceptioLayerPreferences.new({}), :rail_collapsed?,
      "personne n'ayant rien demandé, le rail est OUVERT — l'éditeur d'hier"
  end

  test "le rail replié arrive replié, sans clignotement" do
    connecter(@designer)

    masquer!(ui: { "rail" => "collapsed" })
    assert_response :no_content

    get project_conception_editor_path(@design)
    assert_response :success

    assert_equal ConceptioHelper::RAIL_ASIDE_COLLAPSED, rail_aside["class"],
      "le HTML servi porte déjà `hidden` SANS `lg:flex` — l'état n'est pas corrigé après coup (ISC-1214)"
    assert_not_includes rail_aside["class"], "lg:flex"
    assert_equal ConceptioHelper::RAIL_HANDLE_COLLAPSED, rail_handle["class"],
      "et la poignée est là, servie, pas posée par le JavaScript au montage"
    assert_includes rail_handle["class"], "lg:flex"
    assert_equal "false", rail_handle["aria-expanded"]
  end

  test "sans préférence, le rail est ouvert et la poignée ne prend aucune place" do
    connecter(@designer)
    get project_conception_editor_path(@design)

    assert_equal ConceptioHelper::RAIL_ASIDE_OPEN, rail_aside["class"]
    assert_includes rail_aside["class"], "lg:flex"
    assert_not_includes rail_handle["class"], "lg:flex",
      "la poignée reste `hidden` à tous les paliers tant que le rail est là"
    assert_equal "true", rail_handle["aria-expanded"]
  end

  test "replier le rail n'écrit que `ui` et laisse les calques intacts" do
    connecter(@designer)
    masquer!(waspa: { "plants" => { "hidden" => true } })

    masquer!(ui: { "rail" => "collapsed" })

    rangees = @designer.reload.view_preference("conceptio:layers:#{@design.id}")
    assert_equal %w[ui waspa], rangees.keys.sort
    assert_equal({ "rail" => "collapsed" }, rangees["ui"])
    assert_equal true, rangees.dig("waspa", "plants", "hidden"),
      "un delta sur le rail n'efface pas ce que la personne avait masqué"
  end

  test "le rail replié sur un chantier ne l'est pas sur un autre" do
    connecter(@designer)
    masquer!(ui: { "rail" => "collapsed" })

    autre_design = Project.create!(hub: @hub, name: "Wallin", kind: "design",
                                   creator: @designer, access: "all_access")
    autre_concept = autre_design.install_tool!(kind: "plan", creator: @designer).root_recording
    autre_concept.recordable.update!(width_m: 40, height_m: 22.5, calibration: { "px_per_m" => 40 })

    get project_conception_editor_path(autre_design)
    assert_equal ConceptioHelper::RAIL_ASIDE_OPEN, rail_aside["class"],
      "la clé porte son design : replier à Beauvechain ne replie pas Wallin"
  end

  test "le repli du rail suit la personne, pas le poste — et pas les autres" do
    connecter(@designer)
    masquer!(ui: { "rail" => "collapsed" })

    sign_out
    connecter(@autre)
    get project_conception_editor_path(@design)

    assert_equal ConceptioHelper::RAIL_ASIDE_OPEN, rail_aside["class"],
      "le rail replié de A ne se replie pas chez B"
    assert_nil @autre.reload.view_preference("conceptio:layers:#{@design.id}")
  end

  test "un LECTEUR replie son rail comme n'importe qui — ce n'est pas de la conception" do
    connecter(@autre)
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    masquer!(ui: { "rail" => "collapsed" })
    assert_response :no_content

    get project_conception_editor_path(@design)
    assert_equal ConceptioHelper::RAIL_ASIDE_COLLAPSED, rail_aside["class"]
  end

  # Liste FERMÉE, et c'est voulu : le miroir hors-ligne (ISC-1216) rejoue ce JSON
  # tel quel, donc une famille qu'on ajoute au modèle sans l'ajouter ici ne serait
  # jamais rejouée — le rail reviendrait déplié après un aller-retour serveur, et
  # aucune autre assertion ne le dirait. Passée de quatre à cinq le 2026-09-20 :
  # #1322 (`ui`) et #1325 (`backgrounds`) ont ajouté chacune la sienne dans deux PR
  # qui ne se voyaient pas, et c'est cette assertion qui a attrapé la fusion.
  test "l'état servi au client porte les cinq familles" do
    servi = ConceptioLayerPreferences.new({ "ui" => { "rail" => "collapsed" } }).to_json_state

    assert_equal %w[backgrounds geo sketch ui waspa], servi.keys.sort
    assert_equal ConceptioLayerPreferences::SECTIONS.sort, servi.keys.sort,
                 "le JSON servi et le catalogue des sections ne peuvent pas diverger"
    assert_equal({ "rail" => "collapsed" }, servi["ui"],
                 "le miroir hors-ligne doit pouvoir rejouer `ui.rail` comme il rejoue `waspa`")
  end

  private

  # Les deux éléments du rail, lus SUR LE HTML SERVI : c'est là, et nulle part
  # ailleurs, que se prouve l'absence de clignotement.
  def rail_aside = css_select('[data-testid="waspa-layers"]').first
  def rail_handle = css_select('[data-testid="rail-expand"]').first

  def connecter(user, hub: @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  def masquer!(**preferences)
    patch conception_layer_preferences_path,
          params: { concept_id: @concept.id, preferences: preferences.deep_stringify_keys }
  end
end
