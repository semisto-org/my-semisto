require "test_helper"

# #751 — CE QUE LE SERVEUR DOIT TENIR POUR QUE LA SYNCHRO OFFLINE SOIT SÛRE.
#
# Le mode offline vit dans le navigateur ; ce qu'on prouve ici, c'est le contrat
# côté serveur sur lequel il s'appuie, et qui ne se voit nulle part ailleurs :
#
#   1. Un calque créé hors ligne porte l'UUID du navigateur et se rejoue sans
#      jamais faire de doublon — c'est LA condition d'une file qui peut
#      réessayer bêtement (l'événement `online` qui tombe deux fois, une réponse
#      perdue au retour du réseau).
#   2. Ce rejeu reste soumis aux mêmes gardes que tout le reste : lecteur
#      refusé, autre hub 404. Un calque hors ligne n'est pas une porte dérobée.
#   3. Le jeton CSRF se rafraîchit — sans quoi trois heures hors ligne suffisent
#      à perdre toutes les écritures pour une raison sans rapport avec elles.
#   4. Le relais WalOnMap same-origin (la décision documentée dans la PR) porte
#      la MÊME garde que les tuiles, et ne fuit pas d'un hub à l'autre.
class ConceptioOfflineSyncTest < ActionDispatch::IntegrationTest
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
  UID = "0f4b0e26-1f0c-4f4e-9a3e-4c1cbb51f0a1".freeze

  def replay_create(uid: UID, name: nil, scene: @scene)
    post conception_sketch_layers_path,
         params: { concept_id: scene.id, client_uid: uid, name: name }.compact.to_json,
         headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
  end

  # ── 1. Le rejeu ────────────────────────────────────────────────────────────

  test "a layer created offline carries its client uid and is composed once" do
    assert_difference -> { Recording.where(recordable_type: "SketchLayer").count }, 1 do
      replay_create(name: "Croquis de terrain")
    end
    assert_response :created

    layer = Recording.where(recordable_type: "SketchLayer").order(:id).last
    assert_equal UID, layer.recordable.client_uid
    assert_equal "Croquis de terrain", layer.recordable.name
    assert_equal @scene.id, layer.parent_id
  end

  test "replaying the same creation is idempotent — same layer, no duplicate" do
    replay_create
    first = JSON.parse(response.body)["id"]

    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      replay_create
    end
    assert_response :ok
    assert_equal first, JSON.parse(response.body)["id"], "le rejeu rend le calque déjà composé"
  end

  test "the strokes patch that follows a replayed creation lands on that layer" do
    replay_create
    layer = Recording.find(JSON.parse(response.body)["id"])

    patch conception_sketch_layer_path(layer),
          params: { sketch_layer: { strokes: [ STROKE ] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :ok
    assert_equal [ STROKE ], layer.recordable.reload.strokes

    # Et le rejeu du couple création+traits, une seconde fois, ne duplique rien
    # et n'écrase pas ce qui vient d'être écrit.
    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      replay_create
    end
    assert_equal [ STROKE ], layer.recordable.reload.strokes
  end

  test "the same client uid on another concept is a conflict, not a silent move" do
    replay_create
    other_scene = Recording.compose!(bucket: @design, creator: @user,
                                     recordable: Concept.new(width_m: 20, height_m: 11.25), title: "Autre concept")
    Tool.create!(project: @design, kind: "plan", root_recording: other_scene, position: 98)

    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      replay_create(scene: other_scene)
    end
    assert_response :conflict
  end

  test "creation without a client uid keeps working — the online path is untouched" do
    assert_difference -> { Recording.where(recordable_type: "SketchLayer").count }, 1 do
      post conception_sketch_layers_path,
           params: { concept_id: @scene.id }.to_json,
           headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    end
    assert_response :created
    assert_nil Recording.where(recordable_type: "SketchLayer").order(:id).last.recordable.client_uid
  end

  # ── 2. Les gardes tiennent aussi sur le rejeu ──────────────────────────────

  test "a reader replaying an offline creation is refused" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      replay_create
    end
    assert_response :forbidden
  end

  test "replaying into another hub's concept is a 404" do
    other_hub = hubs(:catalunya)
    stranger = users(:two)
    Membership.find_or_create_by!(user: stranger, hub: other_hub).update!(role: "admin")
    other_design = Project.create!(hub: other_hub, name: "Ailleurs", kind: "design",
                                   creator: stranger, access: "all_access")
    other_scene = Recording.compose!(bucket: other_design, creator: stranger,
                                     recordable: Concept.new(width_m: 30, height_m: 16.875), title: "Concept")
    Tool.create!(project: other_design, kind: "plan", root_recording: other_scene, position: 99)

    assert_no_difference -> { Recording.where(recordable_type: "SketchLayer").count } do
      replay_create(scene: other_scene)
    end
    assert_response :not_found
  end

  # ── 3. Le jeton frais ──────────────────────────────────────────────────────

  test "the csrf endpoint hands a usable token to the sync queue" do
    get csrf_token_path, headers: { "Accept" => "application/json" }
    assert_response :success
    assert JSON.parse(response.body)["token"].present?, "la file doit repartir avec un jeton"
  end

  test "the csrf endpoint is authenticated like everything else" do
    delete session_path if respond_to?(:session_path)
    reset!
    get csrf_token_path, headers: { "Accept" => "application/json" }
    assert_response :redirect
  end

  # ── 4. Le relais WalOnMap ──────────────────────────────────────────────────

  test "the geo layer relay refuses a concept that is not anchored" do
    get concept_geo_layer_path(@scene, "ortho")
    assert_response :not_found
  end

  test "the geo layer relay refuses an unknown or computed layer kind" do
    get concept_geo_layer_path(@scene, "pas-un-calque")
    assert_response :not_found
    # `topo` (les courbes de niveau) est CALCULÉ par la vue depuis la grille MNT :
    # il n'y a pas d'image à relayer, et le relais ne doit pas prétendre le contraire.
    get concept_geo_layer_path(@scene, "topo")
    assert_response :not_found
  end

  test "the geo layer relay does not leak across hubs" do
    other_hub = hubs(:catalunya)
    stranger = users(:two)
    Membership.find_or_create_by!(user: stranger, hub: other_hub).update!(role: "admin")
    other_design = Project.create!(hub: other_hub, name: "Ailleurs", kind: "design",
                                   creator: stranger, access: "all_access")
    other_scene = Recording.compose!(bucket: other_design, creator: stranger,
                                     recordable: Concept.new(width_m: 30, height_m: 16.875), title: "Concept")
    Tool.create!(project: other_design, kind: "plan", root_recording: other_scene, position: 99)

    get concept_geo_layer_path(other_scene, "ortho")
    assert_response :not_found
  end

  # ── 5. L'écran ─────────────────────────────────────────────────────────────

  test "the plan view offers the offline button and the relay URL of its geo layers" do
    get project_conception_editor_path(@design)
    assert_response :success
    assert_select "[data-testid=offline-toggle]"
    assert_select "[data-testid=offline-gauge]"
    assert_includes response.body, "offline-texts-value", "les libellés du mode offline partent au contrôleur"
  end

  # LA GARDE DU PIÈGE YAML, PAYÉE UNE FOIS. `off:` et `on:` sont lus par YAML 1.1
  # comme les booléens `false` et `true` : les libellés existaient, `t(…offline.off)`
  # rendait « translation missing », et le HTML de ce message a cassé l'attribut
  # `title` du bouton — renversant TOUTE la bande basse de l'éditeur, croquis et
  # calques de données compris. Trois bancs système rouges pour deux mots de deux
  # lettres. Ce test relit le catalogue : plus jamais de clé non-chaîne ici.
  test "the offline label catalogue has only string keys — no YAML boolean trap" do
    labels = I18n.t("conceptio.editor.offline")
    assert_kind_of Hash, labels
    labels.each_key do |key|
      assert_kind_of Symbol, key, "clé #{key.inspect} lue comme #{key.class} — YAML a mangé un `on`/`off`/`yes`/`no`"
    end
    assert labels.values.all?(String), "chaque libellé du mode offline est une chaîne"
    assert_equal "Mode offline", labels[:button_off]
  end

  test "a reader gets no offline button — there is nothing to take to the field" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    get project_conception_editor_path(@design)
    assert_response :success
    assert_select "[data-testid=offline-toggle]", false, "le lecteur n'emporte pas le plan"
  end
end
