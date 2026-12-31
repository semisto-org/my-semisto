require "test_helper"

# #1325 (ISC-1373/1374/1376/1377) — PLUSIEURS FONDS PAR SCÈNE, ET CHACUN CHOISIT
# LE SIEN.
#
# Michael, 2026-09-19 : « Là, pour le moment, on n'a qu'un seul fond. J'aimerais
# bien pouvoir dire : j'ai un autre fond qui est la vue drone de l'automne 2025,
# puis encore un autre qui est la vue drone de 2026, et pouvoir choisir mon fond
# en fonction de ce que je suis en train de faire. »
#
# Ce banc porte les deux frontières qui ne se négocient pas :
#   · AJOUTER / RENOMMER / ORDONNER / POSER / SUPPRIMER = écritures de
#     conception, réservées à l'éditeur ;
#   · CHOISIR CE QU'ON REGARDE = préférence de vue, ouverte à tout membre, et
#     strictement personnelle.
class ConceptioBackgroundsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt à deux fonds", kind: "design",
                              creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 100, height_m: 56.25), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def concept = @scene.recordable.reload

  def photo(name = "vue-drone-automne.jpg")
    Rack::Test::UploadedFile.new(StringIO.new("jpeg"), "image/jpeg", true, original_filename: name)
  end

  def upload!(name = "vue-drone-automne.jpg")
    post conception_backgrounds_path, params: { concept_id: @scene.id, background: { image: photo(name) } }
  end

  def two_backgrounds!
    a = concept.add_background!({ io: StringIO.new("a"), filename: "a.jpg", content_type: "image/jpeg" },
                                name: "Drone automne 2025")
    b = concept.add_background!({ io: StringIO.new("b"), filename: "b.jpg", content_type: "image/jpeg" },
                                name: "Drone été 2026")
    [ a, b ]
  end

  # ── ISC-1373 : ajouter, nommer, ordonner, supprimer ─────────────────────
  test "téléverser AJOUTE un fond et pré-remplit son nom depuis le fichier" do
    assert_difference -> { concept.backgrounds.count }, 1 do
      upload!("vue_drone-automne.jpg")
    end
    assert_redirected_to project_conception_editor_path(@design)

    background = concept.backgrounds.last
    assert_equal "vue drone automne", background.name, "le nom se pré-remplit du fichier, sans son extension"
    assert background.image.attached?
    assert_equal background.id, concept.default_background_id, "le premier fond devient le défaut"
  end

  test "un second téléversement s'ajoute sans toucher au premier ni au défaut" do
    upload!("automne.jpg")
    first = concept.default_background_id

    assert_difference -> { concept.backgrounds.count }, 1 do
      upload!("ete.jpg")
    end
    assert_equal first, concept.default_background_id, "ajouter ne redéfinit jamais le défaut tout seul"
  end

  test "un formulaire vide le dit au lieu de créer un fond sans image" do
    assert_no_difference -> { concept.backgrounds.count } do
      post conception_backgrounds_path, params: { concept_id: @scene.id, background: { image: "" } }
    end
    assert_equal I18n.t("conceptio.editor.backgrounds.missing_file"), flash[:alert]
  end

  test "le rail liste les fonds, marque le défaut et porte le formulaire d'ajout" do
    a, b = two_backgrounds!

    get project_conception_editor_path(@design)
    assert_response :success
    assert_select '[data-testid="backgrounds"]'
    assert_select %([data-testid="background-row-#{a.id}"])
    assert_select %([data-testid="background-row-#{b.id}"])
    assert_select %([data-testid="background-default-#{a.id}"]), 1, "l'étoile marque le fond par défaut"
    assert_select %([data-testid="background-default-#{b.id}"]), false
    assert_select '[data-testid="background-add"]'
    assert_select %([data-testid="background-choose-#{b.id}"])
  end

  test "renommer, définir par défaut et réordonner passent par le menu du fond" do
    a, b = two_backgrounds!

    patch conception_background_path(b), params: { background: { name: "Vue drone été 2026" } }
    assert_equal "Vue drone été 2026", b.reload.name

    patch conception_background_path(b), params: { make_default: "1" }
    assert_equal b.id, concept.default_background_id

    patch conception_background_path(b), params: { move: "up" }
    assert_equal [ b.id, a.id ], concept.backgrounds.ordered.map(&:id)

    patch conception_background_path(b), params: { move: "down" }
    assert_equal [ a.id, b.id ], concept.backgrounds.ordered.map(&:id)
  end

  test "supprimer le défaut promeut le suivant ; le dernier parti, la scène retrouve son état vide" do
    a, b = two_backgrounds!

    delete conception_background_path(a)
    assert_equal b.id, concept.default_background_id, "le suivant prend la place"

    delete conception_background_path(b)
    assert_nil concept.default_background_id

    get project_conception_editor_path(@design)
    assert_response :success
    assert_select '[data-testid="canvas-empty"]', 1, "l'état vide d'avant #1325 revient tel quel"
    assert_select '[data-testid="background-image"]', false
  end

  # Le bouton de suppression PORTE sa confirmation : toute suppression confirme
  # (règle Michael) — une ortho de 15 ha ne se retéléverse pas d'un clic.
  test "la suppression d'un fond demande confirmation dans la page" do
    a, = two_backgrounds!

    get project_conception_editor_path(@design)
    assert_select %(form[action="#{conception_background_path(a)}"][data-turbo-confirm]), 1
  end

  # ── ISC-1373 : la garde d'écriture ──────────────────────────────────────
  test "un lecteur ne peut ni ajouter, ni renommer, ni supprimer un fond" do
    a, = two_backgrounds!
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    assert_no_difference -> { concept.backgrounds.count } do
      upload!
      patch conception_background_path(a), params: { background: { name: "Volé" } }
      delete conception_background_path(a)
    end
    assert_equal "Drone automne 2025", a.reload.name, "le lecteur n'a rien renommé"
  end

  # ── ISC-1374 : chacun regarde le fond qu'il veut ────────────────────────
  test "la page sert le fond choisi par CETTE personne, rendu — pas le défaut" do
    a, b = two_backgrounds!

    get project_conception_editor_path(@design)
    assert_select %([data-testid="background-image"][data-background-id="#{a.id}"]), 1

    patch conception_layer_preferences_path,
          params: { concept_id: @scene.id, preferences: { backgrounds: { active: b.id } } }
    assert_response :no_content

    get project_conception_editor_path(@design)
    assert_select %([data-testid="background-image"][data-background-id="#{b.id}"]), 1,
                  "servi RENDU : aucun `apply()` au montage ne doit corriger la page"
    assert_select %([data-testid="background-choose-#{b.id}"][checked]), 1
  end

  # Choisir ce qu'on regarde N'EST PAS de la conception : un lecteur en réunion
  # bascule de la vue d'automne à celle de l'été. La garde d'éditeur n'a rien à
  # faire ici — et c'est exactement le piège d'ISC-1212.
  test "un LECTEUR peut choisir le fond qu'il regarde" do
    _a, b = two_backgrounds!
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    patch conception_layer_preferences_path,
          params: { concept_id: @scene.id, preferences: { backgrounds: { active: b.id } } }
    assert_response :no_content

    get project_conception_editor_path(@design)
    assert_select %([data-testid="background-image"][data-background-id="#{b.id}"]), 1
  end

  test "une préférence qui désigne un fond disparu retombe sur le défaut au lieu d'un écran vide" do
    a, b = two_backgrounds!
    patch conception_layer_preferences_path,
          params: { concept_id: @scene.id, preferences: { backgrounds: { active: b.id } } }
    delete conception_background_path(b)

    get project_conception_editor_path(@design)
    assert_response :success
    assert_select %([data-testid="background-image"][data-background-id="#{a.id}"]), 1
  end

  # ── ISC-1375 : la pose ──────────────────────────────────────────────────
  test "poser un fond rend un JSON et le transform suit, sans toucher à la scène" do
    a, = two_backgrounds!
    before = [ concept.width_m, concept.height_m, concept.calibration ]

    patch conception_background_path(a),
          params: { pose: { scale: 0.5, dx: 0.25, dy: -0.1, rotation: 90 } }.to_json,
          headers: { "CONTENT_TYPE" => "application/json" }

    assert_response :ok
    body = JSON.parse(response.body)
    assert_in_delta 0.5, body.dig("pose", "scale"), 0.0001
    assert_in_delta 0.25, body.dig("pose", "dx"), 0.0001
    assert_in_delta 90.0, body["rotation"], 0.0001
    assert_includes body["transform"], "translate(400.0 -90.0)"

    assert_equal before, [ concept.width_m, concept.height_m, concept.calibration ],
                 "poser le fond ne recalcule RIEN de la scène : les plants ne bougent pas"

    get project_conception_editor_path(@design)
    assert_select '[data-testid="background-image"]' do |items|
      assert_equal a.reload.svg_transform, items.first["transform"]
    end
  end

  test "le panneau de pose n'existe que pour un éditeur" do
    two_backgrounds!

    get project_conception_editor_path(@design)
    assert_select '[data-testid="background-pose-panel"]', 1

    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    get project_conception_editor_path(@design)
    assert_select '[data-testid="background-pose-panel"]', false
  end

  test "un lecteur ne peut pas poser un fond" do
    a, = two_backgrounds!
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    patch conception_background_path(a),
          params: { pose: { scale: 3.0 } }.to_json,
          headers: { "CONTENT_TYPE" => "application/json" }

    assert a.reload.neutral_pose?, "le lecteur n'a pas bougé le fond"
  end

  # ── L'isolation inter-hubs ──────────────────────────────────────────────
  test "un utilisateur d'un autre hub ne voit ni ne touche les fonds de cette scène" do
    a, = two_backgrounds!

    stranger = users(:two)
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: stranger, hub: other_hub).update!(role: "admin")
    sign_in_as stranger
    post switch_hub_path(other_hub)

    patch conception_background_path(a), params: { background: { name: "Volé" } }
    assert_response :not_found
    delete conception_background_path(a)
    assert_response :not_found
    post conception_backgrounds_path, params: { concept_id: @scene.id, background: { image: photo } }
    assert_response :not_found

    assert_equal "Drone automne 2025", a.reload.name
  end

  # ── ISC-1376 : le hors-ligne et la délégation ───────────────────────────
  #
  # Le mode offline met en cache ce que la PAGE porte — donc le fond ACTIF de
  # cette personne, puisque c'est lui que le serveur a rendu. Rien à réécrire
  # côté client : c'est le rendu qui décide, et c'est ce qu'on prouve ici.
  test "la page hors ligne emporte le fond ACTIF, pas seulement le défaut" do
    _a, b = two_backgrounds!
    patch conception_layer_preferences_path,
          params: { concept_id: @scene.id, preferences: { backgrounds: { active: b.id } } }

    get project_conception_editor_path(@design)
    href = css_select('[data-testid="background-image"]').first["href"]
    assert_equal rails_representation_path(b.reload.source(:display)), href,
                 "ce que le service worker mettra en cache est la variante du fond regardé"
  end

  # ── ISC-1377 : l'API ────────────────────────────────────────────────────
  test "l'API rend les fonds d'une scène — id, nom, défaut, pose, URL d'affichage" do
    a, b = two_backgrounds!
    a.update_pose!(scale: 0.8, dx: 0.1, dy: 0.0, rotation: 12)

    token = ApiToken.create!(user: @user, hub: @hub, name: "banc #1325", scopes: %w[projecto])
    get "/api/v1/recordings/#{@scene.id}",
        headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success

    backgrounds = JSON.parse(response.body).dig("recording", "concept", "backgrounds")
    assert_equal [ a.id, b.id ], backgrounds.map { |f| f["id"] }
    assert_equal [ "Drone automne 2025", "Drone été 2026" ], backgrounds.map { |f| f["name"] }
    assert_equal [ true, false ], backgrounds.map { |f| f["default"] }
    assert_in_delta 0.8, backgrounds.first.dig("pose", "scale"), 0.0001
    assert_in_delta 12.0, backgrounds.first.dig("pose", "rotation"), 0.0001
    # `source(:display)` : la variante allégée quand le fichier est analysable,
    # l'original sinon (le repli documenté — un JPEG tronqué ne doit pas rendre
    # un 500). La fixture d'ici n'est pas une vraie image : on vérifie donc que
    # l'URL est bien une URL ActiveStorage, et le banc d'orientation prouve la
    # variante sur une vraie ortho.
    assert_match %r{\A/rails/active_storage/}, backgrounds.first["display_url"]
  end
end
