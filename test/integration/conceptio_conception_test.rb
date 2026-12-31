require "test_helper"

# 7b.4-V1 T2 (ISC-488 + ISC-495 socle) — l'éditeur « Conception » : accès par
# grant ∩ accessible_projects, scène créée au besoin, tracé de patch et pose
# d'éléments WASPA par les formulaires du canvas, panneau de sélection.
class ConceptioConceptionTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def concept_recording
    @design.reload.tools.find_by(kind: "plan")&.root_recording
  end

  test "the editor mounts with header, tabs and tools — and creates the scene lazily" do
    assert_nil concept_recording

    get project_conception_editor_path(@design)

    assert_response :success
    assert_select "[data-testid=editor-project]", text: "Jardin-forêt Dupont"
    assert_select "[data-testid=tab-concept]"
    assert_select "[data-testid=canvas-tools]"
    assert_select "[data-testid=waspa-layers]"
    assert_select "[data-testid=save-state]"
    assert_not_nil concept_recording, "ouvrir l'éditeur crée la scène Concept de l'outil plan"
    assert_equal "Concept", concept_recording.recordable_type
  end

  # ISC-933 (#1052) — RETOURNÉ. Ce test gardait le contraire : « sans le grant
  # conceptio, l'éditeur est refusé ». C'était précisément le défaut relevé sur
  # `app.semisto.org` — un membre du projet ouvrait la page de l'outil puis se
  # faisait refouler au seuil de l'éditeur. L'accès à un écran PAR DESIGN est
  # désormais l'appartenance au projet ; le grant ne gouverne plus que la
  # lentille (Demandes, Projets, Réglages). Le banc complet est dans
  # `conceptio_project_governed_test.rb`.
  test "l'éditeur s'ouvre à un membre du projet SANS le grant conceptio" do
    InterfaceGrant.where(user: @user, hub: @hub, interface: "conceptio").destroy_all
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    get project_conception_editor_path(@design)

    assert_response :success
    assert_select "[data-testid=editor-project]", text: "Jardin-forêt Dupont"
  end

  # #1059 (ISC-949) — CE TEST A CHANGÉ DE SENS, ET C'EST LE SUJET DE L'ISSUE.
  #
  # « a design out of reach is a 404, grant or not » : depuis le 2026-09-03, le
  # grant `conceptio` EST le droit de coordination de l'équipe design. Le
  # chantier n'est plus hors de portée de son porteur — il l'ouvre en lecture.
  # Ce qui reste vrai mot pour mot, et qui garde son test juste dessous : SANS
  # grant, le même chantier n'existe pas.
  test "a design of the hub opens in read for the grant holder" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    closed = Project.create!(hub: @hub, name: "Design confidentiel", kind: "design", creator: users(:two), access: "invite_only")

    get project_conception_editor_path(closed)

    assert_response :success
    assert_select "[data-testid=editor-project]", text: "Design confidentiel"
  end

  test "the same design is a 404 without the grant" do
    foreign = User.create!(email_address: "etranger.editeur@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: foreign, hub: @hub, role: "member")
    closed = Project.create!(hub: @hub, name: "Design confidentiel", kind: "design", creator: users(:two), access: "invite_only")

    sign_in_as foreign
    post switch_hub_path(@hub)
    get project_conception_editor_path(closed)

    assert_response :not_found
  end

  test "drawing a patch composes a recordable under the scene" do
    get project_conception_editor_path(@design)
    concept = concept_recording

    assert_difference -> { Patch.count }, 1 do
      post conception_patches_path, params: {
        concept_id: concept.id,
        patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json }
      }
    end
    rec = concept.children.where(recordable_type: "Patch").last
    assert_redirected_to project_conception_editor_path(@design, selected: rec.id)
    assert_equal "Nouveau patch", rec.recordable.name
    assert_in_delta 0.1, rec.recordable.vertices[0][0], 0.0001

    follow_redirect!
    assert_select "[data-patch-id='#{rec.id}']"
  end

  test "an invalid outline is refused with the canonical toast" do
    get project_conception_editor_path(@design)

    assert_no_difference -> { Patch.count } do
      post conception_patches_path, params: {
        concept_id: concept_recording.id,
        patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ] ].to_json }
      }
    end
    assert_redirected_to project_conception_editor_path(@design)
  end

  test "vertices drag persists as JSON autosave" do
    get project_conception_editor_path(@design)
    rec = Recording.compose!(bucket: @design, creator: @user, parent: concept_recording,
                             recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ] ]),
                             title: "Verger")

    patch conception_patch_path(rec),
          params: { patch: { vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ] ] } },
          as: :json

    assert_response :ok
    assert_in_delta 0.2, rec.recordable.reload.vertices[0][0], 0.0001
  end

  test "renaming and validating a patch through the panel" do
    get project_conception_editor_path(@design)
    rec = Recording.compose!(bucket: @design, creator: @user, parent: concept_recording,
                             recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ] ]),
                             title: "Verger")

    get conception_patch_path(rec)
    assert_response :success
    assert_select "[data-testid=patch-panel]"

    patch conception_patch_path(rec), params: { patch: { name: "Verger nourricier", state: "validated" } }
    assert_redirected_to project_conception_editor_path(@design, selected: rec.id)
    assert_equal "Verger nourricier", rec.recordable.reload.name
    assert_equal "Verger nourricier", rec.reload.title
    assert rec.recordable.validated?
  end

  test "placing WASPA features composes recordables of the right kind" do
    get project_conception_editor_path(@design)
    concept = concept_recording

    assert_difference -> { CanvasFeature.count }, 1 do
      post conception_canvas_features_path, params: {
        concept_id: concept.id,
        canvas_feature: { kind: "structure", points: [ [ 0.3, 0.3 ] ].to_json }
      }
    end
    assert_equal "structure", CanvasFeature.last.kind

    assert_difference -> { CanvasFeature.count }, 1 do
      post conception_canvas_features_path, params: {
        concept_id: concept.id,
        canvas_feature: { kind: "water", points: [ [ 0.1, 0.1 ], [ 0.2, 0.1 ], [ 0.2, 0.2 ] ].to_json }
      }
    end
    assert_equal "water", CanvasFeature.last.kind

    follow_redirect!
    assert_select "[data-layer=water] polygon"
    assert_select "[data-layer=structures] rect"
  end

  # #1059 (ISC-949/950) — le panneau d'un patch se CONSULTE sur un chantier
  # coordonné ; le renommer reste refusé, et le nom ne bouge pas.
  test "a patch from another design is read through the panel routes, never renamed" do
    other = Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: users(:two), access: "invite_only")
    scene = Recording.compose!(bucket: other, creator: users(:two), recordable: Concept.new, title: "Plan")
    rec = Recording.compose!(bucket: other, creator: users(:two), parent: scene,
                             recordable: Patch.new(name: "Secret", vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ] ]),
                             title: "Secret")
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    get conception_patch_path(rec)
    assert_response :success

    patch conception_patch_path(rec), params: { patch: { name: "Piraté" } }
    assert_not response.successful?
    assert_equal "Secret", rec.recordable.reload.name
  end
end
