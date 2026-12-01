require "test_helper"

# 7b.4-V1 T7b (ISC-503) — le rôle Lecteur : bascule de session par design,
# bandeau permanent, mutations refusées au SERVEUR avec le toast canonique
# (le client double d'un toast au clic d'outil) — les annotations et les
# commentaires restent ouverts (« les lecteurs peuvent commenter », ISC-501).
class ConceptioRolesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]), title: "Verger")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def become_reader
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
  end

  test "switching roles wears the banner and the canonical descriptions" do
    get project_conception_editor_path(@design)
    assert_select "[data-testid=reader-banner]", count: 0
    assert_select "[data-testid=role-switch]", text: /Éditeur/
    assert_select "[data-testid=role-editor] span", text: /Tu peux tracer, composer et modifier le projet/
    assert_select "[data-testid=role-reader] span", text: /C'est la vue qui servira de base au viewer porteur de projet/

    become_reader
    assert_equal "Tu es en mode lecteur sur ce design.", flash[:notice]
    get project_conception_editor_path(@design)
    assert_select "[data-testid=reader-banner]", text: "Mode lecteur — consultation seule."
    assert_select "[data-testid=role-switch]", text: /Lecteur/
  end

  test "a reader cannot mutate — every write path answers the canonical alert" do
    become_reader

    assert_no_difference -> { Patch.count } do
      post conception_patches_path, params: { concept_id: @scene.id, patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
    assert_equal "Mode lecteur — consultation seule. Repasse en éditeur pour modifier.", flash[:alert]

    patch conception_patch_path(@patch), params: { patch: { name: "Piraté" } }
    assert_equal "Verger", @patch.recordable.reload.name

    # Le drag JSON répond 403, silencieux.
    patch conception_patch_path(@patch), params: { patch: { vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ] ] } }, as: :json
    assert_response :forbidden

    item = Recording.compose!(bucket: @design, creator: @user,
                              recordable: PaletteItem.new(name: "Ribes nigrum", strata: "shrub"), title: "Cassis")
    assert_no_difference -> { PatchItem.count } do
      post conception_patch_items_path, params: { patch_recording_id: @patch.id, palette_item_id: item.recordable.id }
    end
    assert_no_difference -> { PhaseTransition.count } do
      post project_phase_transitions_path(@design), params: { phase_transition: { to_phase: "offer" } }
    end
    patch project_design_path(@design), params: { project: { design_area_m2: "99" } }
    assert_nil @design.reload.design_area_m2

    # Le calage et le fond (route Concept top-level) sont bloqués aussi.
    patch concept_path(@scene), params: { concept: { calibrate: { ax: "0", ay: "0", bx: "1", by: "0", distance_m: "10" } } }
    assert_equal 10.0, @scene.recordable.reload.width_m.to_f # inchangé
  end

  test "a reader still comments — anchored threads stay open (ISC-501)" do
    become_reader

    assert_difference -> { Annotation.count }, 1 do
      post conception_annotations_path, params: { concept_id: @scene.id, annotation: { body: "Question de lecteur", x: "0.5", y: "0.5" } }
    end
    rec = Annotation.last.recording
    assert_difference -> { Comment.count }, 1 do
      post annotation_comments_path(rec), params: { comment: { body: "Et une réponse." } }
    end
  end

  test "switching back to editor restores every gesture" do
    become_reader
    patch conception_role_path, params: { design_id: @design.id, role: "editor" }
    assert_equal "Tu es de retour en mode éditeur.", flash[:notice]

    assert_difference -> { Patch.count }, 1 do
      post conception_patches_path, params: { concept_id: @scene.id, patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
  end

  test "the reader role is per design" do
    autre = Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: @user, access: "all_access")
    autre_scene = Recording.compose!(bucket: autre, creator: @user, recordable: Concept.new, title: "Concept")
    Tool.create!(project: autre, kind: "plan", root_recording: autre_scene, position: 99)
    become_reader

    assert_difference -> { Patch.count }, 1 do
      post conception_patches_path, params: { concept_id: autre_scene.id, patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
  end
end
