require "test_helper"

# F2 (retour d'usage de Michael, 2026-08-12) — « J'ai posé des éléments faune
# mais je ne sais rien spécifier à ce sujet. J'ai posé un point et je veux
# préciser qu'il s'agit de la présence régulière de blaireaux. »
#
# Un élément de calque posé se DÉCRIT : un libellé qui s'écrit sur le plan, une
# note pour ce qui n'y tient pas, et un retrait à la corbeille. La pose ouvre
# elle-même le panneau — sans quoi le geste s'arrête à un point muet.
class ConceptioCanvasFeaturesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 22.5), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def place_animal(x: 0.5, y: 0.5)
    post conception_canvas_features_path, params: {
      concept_id: @scene.id, canvas_feature: { kind: "animal", points: [ [ x, y ] ].to_json }
    }
    Recording.where(recordable_type: "CanvasFeature").order(:id).last
  end

  test "placing a feature comes back with its panel open" do
    feature = place_animal

    assert_response :redirect
    assert_redirected_to project_conception_editor_path(@design, feature: feature.id)
  end

  test "the panel names the element and the plan carries the label" do
    feature = place_animal

    get conception_canvas_feature_path(feature)
    assert_response :success
    assert_select "[data-testid=feature-panel]"
    assert_select "[data-testid=feature-unnamed-hint]"

    patch conception_canvas_feature_path(feature), params: {
      canvas_feature: { name: "Blaireaux", notes: "Passage régulier le long de la haie nord." }
    }
    assert_response :success

    recordable = feature.reload.recordable.reload
    assert_equal "Blaireaux", recordable.name
    assert_equal "Passage régulier le long de la haie nord.", recordable.notes
    assert_equal "Blaireaux", feature.title, "le titre de la spine suit le libellé"

    get project_conception_editor_path(@design)
    assert_select "[data-feature-label=#{recordable.id}]", text: "Blaireaux"
    assert_select "[data-feature-id=#{feature.id}][data-url=?]", conception_canvas_feature_path(feature)
  end

  test "an unnamed element carries no label on the plan" do
    place_animal

    get project_conception_editor_path(@design)
    assert_select "[data-feature-label]", { count: 0 }, "« Faune » sous chaque épingle serait du bruit"
  end

  test "the four natures are describable, not only fauna" do
    post conception_canvas_features_path, params: {
      concept_id: @scene.id, canvas_feature: { kind: "water", points: [ [ 0.1, 0.1 ], [ 0.3, 0.1 ], [ 0.3, 0.3 ] ].to_json }
    }
    pond = Recording.where(recordable_type: "CanvasFeature").order(:id).last

    patch conception_canvas_feature_path(pond), params: { canvas_feature: { name: "Mare permanente" } }

    assert_equal "Mare permanente", pond.reload.recordable.reload.name
    get project_conception_editor_path(@design)
    assert_select "[data-feature-label]", text: "Mare permanente"
  end

  test "removing an element sends it to the trash, not to destruction" do
    feature = place_animal
    patch conception_canvas_feature_path(feature), params: { canvas_feature: { name: "Blaireaux" } }

    assert_no_difference -> { CanvasFeature.count } do
      delete conception_canvas_feature_path(feature)
    end

    assert_response :see_other
    assert_equal "trashed", feature.reload.status
    get project_conception_editor_path(@design)
    assert_select "[data-feature-id=#{feature.id}]", count: 0
  end

  test "a reader can read an element but not describe it" do
    feature = place_animal
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    get conception_canvas_feature_path(feature)
    assert_response :success, "le panneau reste lisible"

    patch conception_canvas_feature_path(feature), params: { canvas_feature: { name: "Blaireaux" } }
    assert_equal "", feature.reload.recordable.reload.name

    delete conception_canvas_feature_path(feature)
    assert_equal "active", feature.reload.status
  end

  # #1059 (ISC-949/950) — CE TEST A CHANGÉ DE VERDICT, PAS D'INTENTION : le
  # panneau d'un élément se CONSULTE sur un chantier coordonné, il ne s'écrit pas.
  test "an element of a coordinated design is read, never edited" do
    elsewhere = Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: users(:two), access: "invite_only")
    scene = Recording.compose!(bucket: elsewhere, creator: users(:two), recordable: Concept.new, title: "Concept")
    feature = Recording.compose!(bucket: elsewhere, creator: users(:two), parent: scene,
                                 recordable: CanvasFeature.new(kind: "animal", geometry: { "points" => [ [ 0.2, 0.2 ] ] }),
                                 title: "Faune")
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    get conception_canvas_feature_path(feature)
    assert_response :success

    patch conception_canvas_feature_path(feature), params: { canvas_feature: { label: "Piraté" } }
    assert_not response.successful?
    delete conception_canvas_feature_path(feature)
    assert_equal "active", feature.reload.status, "l'élément n'est pas parti à la corbeille"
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
  test "an element of another design is a 404 without membership nor grant" do
    elsewhere = Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: users(:two), access: "invite_only")
    scene = Recording.compose!(bucket: elsewhere, creator: users(:two), recordable: Concept.new, title: "Concept")
    feature = Recording.compose!(bucket: elsewhere, creator: users(:two), parent: scene,
                                 recordable: CanvasFeature.new(kind: "animal", geometry: { "points" => [ [ 0.2, 0.2 ] ] }),
                                 title: "Faune")
    foreign = User.create!(email_address: "etranger.feature@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: foreign, hub: @hub, role: "member")

    sign_in_as foreign
    post switch_hub_path(@hub)
    get conception_canvas_feature_path(feature)
    assert_response :not_found
  end
end
