require "test_helper"

# #1325 (ISC-1372/1375) — LA POSE D'UN FOND, ET CE QU'ELLE NE TOUCHE PAS.
#
# Michael, 2026-09-19 : « j'ai un autre fond qui est la vue drone de l'automne
# 2025, puis encore un autre qui est la vue drone de 2026 ». Deux clichés n'ont
# jamais le même cadrage — sans pose propre, les plants posés sur le premier
# tomberaient à côté sur le second.
#
# Ce banc vérifie les trois choses qui ne se négocient pas : la pose NEUTRE rend
# exactement ce que rendait l'unique fond d'avant #1325 (aucune scène existante
# ne bouge), la pose automatique d'un drone géoréférencé se CALCULE (valeurs
# posées à la main ici, jamais relues du code), et supprimer le fond par défaut
# réassigne le suivant plutôt que de laisser la scène orpheline.
class ConceptBackgroundPoseTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt posé", kind: "design",
                              creator: @user, access: "all_access")
    @recording = Recording.compose!(bucket: @design, creator: @user,
                                    recordable: Concept.new(width_m: 100, height_m: 56.25), title: "Concept")
    @concept = @recording.recordable
  end

  def new_background(**attrs) = @concept.backgrounds.create!({ name: "Vue drone" }.merge(attrs))

  # ── La pose neutre ──────────────────────────────────────────────────────
  test "une pose neutre rend EXACTEMENT la rotation d'avant #1325" do
    background = new_background
    assert background.neutral_pose?
    assert_equal 1.0, background.pose_scale
    assert_equal 0.0, background.pose_dx
    assert_equal 0.0, background.pose_dy

    background.rotate!(degrees: 242.4)
    # La chaîne se réduit à `rotate(242.4 800 450)` : translation nulle, échelle
    # unitaire. C'est ce qui garantit qu'aucune scène migrée ne bouge d'un pixel.
    assert_equal "translate(0.0 0.0) rotate(242.4 800.0 450.0) " \
                 "translate(800.0 450.0) scale(1.0) translate(-800.0 -450.0)",
                 background.svg_transform
  end

  test "une pose posée entre dans le transform, dans l'ordre translate → rotate → scale" do
    background = new_background
    background.update_pose!(scale: 0.5, dx: 0.25, dy: -0.1, rotation: 90)

    assert_equal 0.5, background.pose_scale
    assert_equal 0.25, background.pose_dx
    assert_equal(-0.1, background.pose_dy)
    assert_equal 90.0, background.rotation.to_f
    # 0,25 × 1600 = 400 ; −0,1 × 900 = −90.
    assert_equal "translate(400.0 -90.0) rotate(90.0 800.0 450.0) " \
                 "translate(800.0 450.0) scale(0.5) translate(-800.0 -450.0)",
                 background.svg_transform
  end

  # LE CLIENT N'EST PAS UNE SOURCE DE VÉRITÉ. Une échelle nulle ferait
  # disparaître le fond sans rien dire ; un décalage de dix scènes le sortirait
  # du cadre. On borne, on ne refuse pas — le geste reste fluide.
  test "une pose absurde est bornée plutôt qu'écrite telle quelle" do
    background = new_background
    background.update_pose!(scale: 0, dx: 42, dy: -99)

    assert_equal 0.05, background.pose_scale
    assert_equal 2.0, background.pose_dx
    assert_equal(-2.0, background.pose_dy)
  end

  test "une pose illisible laisse la précédente en place au lieu de la casser" do
    background = new_background
    background.update_pose!(scale: 1.4, dx: 0.2, dy: 0.1)
    background.update_pose!(scale: "n'importe quoi", dx: nil, dy: "")

    assert_equal 1.4, background.pose_scale
    assert_equal 0.2, background.pose_dx
    assert_equal 0.1, background.pose_dy
  end

  test "réinitialiser rend le cadrage d'origine, rotation comprise" do
    background = new_background
    background.update_pose!(scale: 2.0, dx: 0.3, dy: 0.3, rotation: 137)
    background.reset_pose!

    assert background.neutral_pose?
    assert_equal 0.0, background.rotation.to_f
  end

  # ── LA POSE AUTOMATIQUE D'UN DRONE GÉORÉFÉRENCÉ ─────────────────────────
  #
  # Les valeurs attendues sont calculées À LA MAIN ici — jamais relues du code,
  # sans quoi le test ne prouverait que sa propre tautologie.
  #
  # Scène : centre Lambert (186500, 113000), 100 m de large, 56,25 m de haut.
  # Cliché : centre Lambert (186525, 113011,25), 50 m au sol, cap 30°.
  #   dx = (186525 − 186500) / 100 = +0,25 de scène
  #   dy = −(113011,25 − 113000) / 56,25 = −0,2 de scène (le nord monte, Y descend)
  #   scale = 50 / 100 = 0,5
  test "un cliché géoréférencé sur une scène ancrée propose sa pose, calculée" do
    @concept.update!(geo: { "anchor" => { "x" => 186_500.0, "y" => 113_000.0 },
                            "grid" => [ [ 120.0 ] ] })
    background = new_background(drone: { "lambert" => { "x" => 186_525.0, "y" => 113_011.25 },
                                         "scene_width_m" => 50.0, "north_rotation" => 30.0 })

    suggested = background.suggested_pose
    assert_not_nil suggested, "une scène ancrée et un cliché situé suffisent à calculer une pose"
    assert_in_delta 0.5, suggested["scale"], 0.0001
    assert_in_delta 0.25, suggested["dx"], 0.0001
    assert_in_delta(-0.2, suggested["dy"], 0.0001)
    assert_in_delta 30.0, suggested["rotation"], 0.0001
  end

  # La suggestion est PROPOSÉE, jamais appliquée : le GPS d'un drone sans RTK se
  # trompe de 2 à 5 m, et l'œil voit mieux que la métadonnée.
  test "la pose calculée n'est jamais appliquée d'office" do
    @concept.update!(geo: { "anchor" => { "x" => 186_500.0, "y" => 113_000.0 },
                            "grid" => [ [ 120.0 ] ] })
    background = new_background(drone: { "lambert" => { "x" => 186_525.0, "y" => 113_011.25 },
                                         "scene_width_m" => 50.0, "north_rotation" => 30.0 })

    assert background.neutral_pose?, "le fond arrive au cadrage neutre ; la suggestion attend un clic"
    assert_equal 0.0, background.rotation.to_f
  end

  test "sans ancrage ou sans métadonnées, aucune pose n'est fabriquée" do
    sans_ancrage = new_background(drone: { "lambert" => { "x" => 186_525.0, "y" => 113_011.25 },
                                           "scene_width_m" => 50.0 })
    assert_nil sans_ancrage.suggested_pose, "une scène non ancrée ne sait pas où poser un point Lambert"

    @concept.update!(geo: { "anchor" => { "x" => 186_500.0, "y" => 113_000.0 },
                            "grid" => [ [ 120.0 ] ] })
    assert_nil new_background.suggested_pose, "un scan sans GPS ne propose rien"
    assert_nil new_background(drone: { "lambert" => { "x" => 186_525.0, "y" => 113_011.25 } }).suggested_pose,
               "sans largeur au sol, l'échelle serait devinée — on ne devine pas"
  end

  # ── La liste ────────────────────────────────────────────────────────────
  test "le premier fond ajouté devient le défaut, les suivants prennent leur rang" do
    premier = @concept.add_background!({ io: StringIO.new("jpeg"), filename: "automne.jpg",
                                         content_type: "image/jpeg" }, name: "Automne 2025")
    second = @concept.add_background!({ io: StringIO.new("jpeg"), filename: "ete.jpg",
                                        content_type: "image/jpeg" }, name: "Été 2026")

    assert_equal premier.id, @concept.reload.default_background_id
    assert_equal [ premier.id, second.id ], @concept.backgrounds.ordered.map(&:id)
    assert_equal [ 0, 1 ], [ premier.position, second.position ]
    assert_equal "Automne 2025", premier.display_name
  end

  test "supprimer le fond par défaut promeut le suivant ; le dernier parti, la scène est sans fond" do
    premier = @concept.add_background!({ io: StringIO.new("a"), filename: "a.jpg", content_type: "image/jpeg" })
    second = @concept.add_background!({ io: StringIO.new("b"), filename: "b.jpg", content_type: "image/jpeg" })
    assert_equal premier.id, @concept.reload.default_background_id

    premier.destroy!
    @concept.reload.reassign_default_background!
    assert_equal second.id, @concept.reload.default_background_id

    second.destroy!
    @concept.reload.reassign_default_background!
    assert_nil @concept.reload.default_background_id
    assert_not @concept.background?
    assert_nil @concept.background_source(:display), "sans fond, la délégation rend nil — pas une erreur"
  end

  # ISC-1374 — la garde d'appartenance vit à la LECTURE : une préférence qui
  # désigne le fond d'une AUTRE scène (donc potentiellement d'un autre hub) ne
  # doit jamais faire servir cette image-là.
  test "une préférence qui pointe le fond d'une autre scène retombe sur le défaut" do
    mien = @concept.add_background!({ io: StringIO.new("a"), filename: "a.jpg", content_type: "image/jpeg" })

    autre_hub = hubs(:catalunya)
    intrus = users(:two)
    Membership.find_or_create_by!(user: intrus, hub: autre_hub).update!(role: "admin")
    autre_projet = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "design",
                                   creator: intrus, access: "all_access")
    autre_scene = Recording.compose!(bucket: autre_projet, creator: intrus,
                                     recordable: Concept.new(width_m: 10, height_m: 5.6), title: "Concept")
    etranger = autre_scene.recordable.add_background!({ io: StringIO.new("x"), filename: "x.jpg",
                                                        content_type: "image/jpeg" })

    ConceptioLayerPreferences.merge!(user: @user, design_id: @design.id,
                                     patch: { "backgrounds" => { "active" => etranger.id } })

    assert_equal mien.id, @concept.reload.background_for(@user).id,
                 "un fond d'un autre hub ne se sert jamais, même avec une préférence forgée"
  end

  test "la préférence d'une personne ne change le fond de personne d'autre" do
    premier = @concept.add_background!({ io: StringIO.new("a"), filename: "a.jpg", content_type: "image/jpeg" })
    second = @concept.add_background!({ io: StringIO.new("b"), filename: "b.jpg", content_type: "image/jpeg" })

    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub).update!(role: "admin")
    ConceptioLayerPreferences.merge!(user: @user, design_id: @design.id,
                                     patch: { "backgrounds" => { "active" => second.id } })

    assert_equal second.id, @concept.reload.background_for(@user).id
    assert_equal premier.id, @concept.background_for(autre).id, "l'autre garde le fond par défaut"
  end
end
