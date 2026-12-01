require "test_helper"

# ISC-602→609 — les calques de croquis : les notes de terrain dessinées à main
# levée sur le plan. Création (le premier trait crée son calque), autosave des
# traits (PATCH JSON), renommage, retrait (corbeille spine), le lecteur refusé,
# et l'écran qui émet la donnée pour le rendu client.
class ConceptioSketchLayersTest < ActionDispatch::IntegrationTest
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

  STROKE = { "tool" => "pen", "color" => "#1a1a1a", "size" => 5,
             "points" => [ [ 0.1, 0.2, 0.5 ], [ 0.3, 0.4, 0.7 ] ] }.freeze

  def create_layer(name: nil)
    post conception_sketch_layers_path,
         params: { concept_id: @scene.id, name: name }.compact.to_json,
         headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    Recording.where(recordable_type: "SketchLayer").order(:id).last
  end

  test "creating a layer composes a spine child with a dated default name" do
    layer = create_layer

    assert_response :created
    assert_equal @scene.id, layer.parent_id
    assert_match(/\ACroquis du /, layer.recordable.name)
    assert_equal layer.recordable.name, layer.title, "le titre de la spine porte le nom"
    assert_equal layer.id, JSON.parse(response.body)["id"]
  end

  test "strokes autosave replaces the layer's strokes (JSON, silent)" do
    layer = create_layer

    patch conception_sketch_layer_path(layer),
          params: { sketch_layer: { strokes: [ STROKE ] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :ok
    assert_equal [ STROKE ], layer.recordable.reload.strokes

    patch conception_sketch_layer_path(layer),
          params: { sketch_layer: { strokes: [] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :ok
    assert_equal [], layer.recordable.reload.strokes, "la gomme peut tout retirer"
  end

  test "malformed strokes are refused and nothing is written" do
    layer = create_layer

    patch conception_sketch_layer_path(layer),
          params: { sketch_layer: { strokes: [ STROKE.merge("color" => "rouge") ] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :unprocessable_content
    assert_equal [], layer.recordable.reload.strokes
  end

  test "renaming updates the layer and the spine title" do
    layer = create_layer

    patch conception_sketch_layer_path(layer), params: { sketch_layer: { name: "Relevé haies nord" } }
    assert_redirected_to project_conception_editor_path(@design)
    assert_equal "Relevé haies nord", layer.recordable.reload.name
    assert_equal "Relevé haies nord", layer.reload.title
  end

  test "destroying sends the layer to the spine trash" do
    layer = create_layer

    delete conception_sketch_layer_path(layer)
    assert_redirected_to project_conception_editor_path(@design)
    assert_equal "trashed", layer.reload.status, "corbeille, pas destruction : le croquis se récupère"
  end

  test "the editor serves the layer data for client rendering, stacked above the plan" do
    layer = create_layer
    layer.recordable.update!(strokes: [ STROKE ])

    get project_conception_editor_path(@design)
    assert_response :success
    # Le groupe croquis, avec sa donnée et son URL d'autosave.
    assert_select "g[data-layer=sketch][pointer-events=none]" do
      assert_select "g[data-sketch-layer='#{layer.id}'][data-url=?]", conception_sketch_layer_path(layer)
    end
    # ISC-604 — l'EMPILEMENT est structurel : dans un SVG, ce qui vient après
    # se peint au-dessus. Le groupe croquis doit suivre le calque plants.
    body = response.body
    assert_operator body.index('data-layer="sketch"'), :>, body.index('data-layer="plants"'),
                    "les croquis se peignent au-dessus des plants"
    # Le panneau et sa liste (rafraîchie en live via data-sketch-panel).
    assert_select "[data-testid=sketch-panel]"
    assert_select "[data-sketch-panel] [data-sketch-row][data-layer-id='#{layer.id}']"
    # La donnée servie est bien le JSON des traits.
    assert_includes body, "data-strokes", "le groupe porte ses traits pour le rendu client"
  end

  test "a reader is refused on every mutation (ISC-609)" do
    layer = create_layer
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    post conception_sketch_layers_path,
         params: { concept_id: @scene.id }.to_json,
         headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :forbidden

    patch conception_sketch_layer_path(layer),
          params: { sketch_layer: { strokes: [ STROKE ] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :forbidden
    assert_equal [], layer.recordable.reload.strokes
  end

  # #1059 (ISC-950) — CE TEST A CHANGÉ DE VERDICT, PAS D'INTENTION.
  #
  # Depuis le 2026-09-03, le grant `conceptio` est le droit de coordination : ce
  # design EXISTE pour ce porteur, il le voit dans la lentille. Le refus ne peut
  # donc plus être « ça n'existe pas », il devient « tu ne le dessines pas ».
  # L'autosave JSON répond 403 silencieux — la forme d'`ensure_editor!` pour un
  # appel machine, inchangée depuis ISC-503.
  test "a layer of a coordinated design cannot be drawn on" do
    layer = create_layer
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub)
    InterfaceGrant.find_or_create_by!(user: autre, hub: @hub, interface: "conceptio")
    @design.update!(access: "invite_only")

    sign_in_as autre
    post switch_hub_path(@hub)
    patch conception_sketch_layer_path(layer),
          params: { sketch_layer: { strokes: [ STROKE ] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :forbidden
    assert_equal [], layer.recordable.reload.strokes, "le calque n'a pas reçu un seul trait"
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
  test "a layer of another design is a 404 without membership nor grant" do
    layer = create_layer
    etranger = User.create!(email_address: "etranger.croquis@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    @design.update!(access: "invite_only")

    sign_in_as etranger
    post switch_hub_path(@hub)
    patch conception_sketch_layer_path(layer),
          params: { sketch_layer: { strokes: [ STROKE ] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :not_found
    assert_equal [], layer.recordable.reload.strokes
  end

  test "the stroke autosave broadcast carries its author (ISC-608)" do
    layer = create_layer
    payloads = []
    stub_singleton(ActionCable.server, :broadcast, ->(channel, data) { payloads << [ channel, data ] }) do
      patch conception_sketch_layer_path(layer),
            params: { sketch_layer: { strokes: [ STROKE ] } }.to_json,
            headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    end
    assert_response :ok
    channel, data = payloads.last
    assert_equal "conception_#{@design.id}", channel
    assert_equal "mutation", data["kind"]
    assert_equal @user.id, data.dig("user", "id"),
                 "l'auteur voyage avec la mutation : son propre client ne se rafraîchit pas en plein trait"
  end
end
