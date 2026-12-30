require "test_helper"

# 7b.4-V1 T6 (ISC-496/499) — le placement précis par les routes de l'éditeur
# (générer jusqu'à la quantité maître, ajuster en JSON, retirer en bloc) et le
# calage d'échelle (le segment + distance rend surfaces et alertes fiables).
class ConceptioPlacementTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user, recordable: Concept.new, title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                recordable: Patch.new(name: "Verger", vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ]),
                                title: "Verger")
    @cassis = Recording.compose!(bucket: @design, creator: @user,
                                 recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub"),
                                 title: "Cassissier")
    @line = Recording.compose!(bucket: @design, creator: @user, parent: @patch,
                               recordable: PatchItem.new(palette_item: @cassis.recordable, quantity: 8), title: nil)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "placing generates the missing markers up to the master quantity, then stays put" do
    assert_difference -> { PlantMarker.count }, 8 do
      post conception_plant_markers_path, params: { patch_recording_id: @patch.id, palette_item_id: @cassis.recordable.id }
    end
    assert_redirected_to project_conception_editor_path(@design, selected: @patch.id, zoom: 1)

    # Le panneau affiche « placés 8/8 » et le geste de génération disparaît.
    get conception_patch_path(@patch)
    assert_select "[data-testid=placed-count-#{@line.id}]", text: "placés 8/8"
    assert_select "[data-testid=place-markers-#{@line.id}]", count: 0
    assert_select "[data-testid=clear-markers-#{@line.id}]"

    # Re-poster ne duplique rien : tout est déjà placé.
    assert_no_difference -> { PlantMarker.count } do
      post conception_plant_markers_path, params: { patch_recording_id: @patch.id, palette_item_id: @cassis.recordable.id }
    end

    # La quantité maître monte → seul le manque se génère.
    @line.recordable.update!(quantity: 11)
    assert_difference -> { PlantMarker.count }, 3 do
      post conception_plant_markers_path, params: { patch_recording_id: @patch.id, palette_item_id: @cassis.recordable.id }
    end
  end

  test "a marker drag persists as silent JSON autosave" do
    @patch.recordable.seed_markers!(palette_item: @cassis.recordable, count: 1, creator: @user)
    marker = @patch.recordable.marker_recordings.first

    patch conception_plant_marker_path(marker), params: { plant_marker: { x: 0.41, y: 0.37 } }, as: :json
    assert_response :ok
    assert_in_delta 0.41, marker.recordable.reload.x.to_f, 0.0001
  end

  test "clearing trashes the line's markers in one confirmed gesture" do
    @patch.recordable.seed_markers!(palette_item: @cassis.recordable, count: 5, creator: @user)
    delete destroy_all_conception_plant_markers_path, params: { patch_recording_id: @patch.id, palette_item_id: @cassis.recordable.id }
    assert_response :see_other
    assert_equal 0, @patch.recordable.marker_recordings.count
    assert_equal 5, @patch.children.where(recordable_type: "PlantMarker", status: "trashed").count
  end

  test "calibrating through the editor makes surfaces and the scale alert real (ISC-496)" do
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=alert-row]", text: /Surface non calée à l'échelle/

    patch concept_path(@scene), params: { concept: { calibrate: { ax: "0.25", ay: "0.5", bx: "0.75", by: "0.5", distance_m: "20" } } },
                                headers: { "HTTP_REFERER" => project_conception_editor_path(@design) }
    assert_redirected_to project_conception_editor_path(@design) # redirect_back — on revient à l'éditeur
    assert_equal 40.0, @scene.recordable.reload.width_m.to_f

    get project_conception_editor_path(@design)
    assert_select "[data-testid=scale-indicator]", text: "échelle calée · 40 px = 1 m"
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=alert-row]", text: /Surface non calée/, count: 0
    assert_select "[data-testid=kpi-area] .text-2xl", text: "144" # 0,4×0,4 du monde 40×22,5 = 144 m²
  end

  test "an invalid calibration is refused with the canonical alert" do
    patch concept_path(@scene), params: { concept: { calibrate: { ax: "0.5", ay: "0.5", bx: "0.5", by: "0.5", distance_m: "10" } } }
    assert_equal "Calage impossible : il faut deux points distincts et une distance positive.", flash[:alert]
    assert_not @scene.recordable.reload.calibrated?
  end

  # #1059 (ISC-950) — CE TEST A CHANGÉ DE VERDICT, PAS D'INTENTION. Le chantier
  # est désormais VISIBLE au porteur du grant (droit de coordination) : le refus
  # devient « tu ne places pas » au lieu de « ça n'existe pas ». La garde spine
  # inter-projets, elle, ne dépend d'aucun accès — elle est au MODÈLE, et c'est
  # exactement pourquoi elle est encore là sans une ligne de retouche.
  test "placement routes of a coordinated design are refused, and the cross-project guard holds" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    other = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    other.project_memberships.find_or_create_by!(user: users(:two))
    # #1170 — le décor est écrit par son membre.
    closed_patch = ecrire_en_tant_que(users(:two)) do
      scene = Recording.compose!(bucket: other, creator: users(:two), recordable: Concept.new, title: "Concept")
      Recording.compose!(bucket: other, creator: users(:two), parent: scene,
                         recordable: Patch.new(name: "Secret", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]), title: "Secret")
    end

    assert_no_difference -> { PlantMarker.count } do
      post conception_plant_markers_path, params: { patch_recording_id: closed_patch.id, palette_item_id: @cassis.recordable.id }
    end
    assert_not response.successful?

    # La garde spine inter-projets (T1) tient toujours pour les marqueurs semés.
    assert_raises(ActiveRecord::RecordInvalid) do
      ecrire_en_tant_que(users(:two)) do
        Recording.compose!(bucket: other, creator: users(:two), parent: closed_patch,
                           recordable: PlantMarker.new(x: 0.5, y: 0.5, number: 1, palette_item_id: @cassis.recordable.id), title: nil)
      end
    end
  end

  # #1089 (ISC-970→972) A RENDU CE REFUS UNIFORME, et c'est une bonne nouvelle.
  #
  # Quand #1059 a écrit cette probe, elle devait constater un écart : sur les
  # gestes du canvas — montés à plat, hors du bloc `designs` — le refus de GRANT
  # (302 vers `/`) tombait AVANT le scoping projet, là où les écrans par design
  # rendaient 404. Deux formes pour le même refus, selon la route.
  #
  # #1089 avait neutralisé le grant sur ces contrôleurs (`Conceptio::ProjectGoverned`) ;
  # la Phase 4 de l'epic #1014 (ISC-848) a retiré la cause plutôt que le symptôme —
  # ils sont sortis de la lentille (`Conception::BaseController`, sous `/conception/…`)
  # et le module a disparu avec. Le grant ne garde plus la porte, c'est le PROJET qui répond. La probe revient
  # donc à la seule réponse qui vaille — **404, ni membre ni porteur du grant,
  # partout**. C'est la question 1 de la règle écrite en tête de
  # `ConceptionEditorRole`.
  test "placement routes of another design are a 404 without membership nor grant" do
    foreign = User.create!(email_address: "etranger.place@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: foreign, hub: @hub, role: "member")
    other = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    scene = Recording.compose!(bucket: other, creator: users(:two), recordable: Concept.new, title: "Concept")
    closed_patch = Recording.compose!(bucket: other, creator: users(:two), parent: scene,
                                     recordable: Patch.new(name: "Secret", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]), title: "Secret")

    sign_in_as foreign
    post switch_hub_path(@hub)
    assert_no_difference -> { PlantMarker.count } do
      post conception_plant_markers_path, params: { patch_recording_id: closed_patch.id, palette_item_id: @cassis.recordable.id }
    end
    assert_response :not_found
  end
end
