require "test_helper"

# 7b.4-V1.x T6 (ISC-525→527) — la scène temporelle. Ce banc tient le CONTRAT DU
# PAYLOAD : tous les nombres affichés viennent d'ici, image par image. Si une
# série change de forme, la vue ment en silence — d'où ces assertions de forme
# autant que de valeur.
class TemporalSceneTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @design = Project.create!(hub: @hub, name: "Verger temporel", kind: "design", creator: @user, access: "all_access")
    @concept_recording = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @concept = @concept_recording.recordable
    # Scène calée : 40 m × 24,8 m — sans calage, aucune surface, donc aucun couvert.
    @concept.update!(width_m: 40, height_m: 25, calibration: { "px_per_m" => 25.0 })

    palette = @design.install_tool!(kind: "palette", creator: @user).root_recording
    genus = Plant::Genus.create!(latin_name: "Malus")
    species = Plant::Species.create!(genus: genus, latin_name: "Malus domestica",
                                     spread_min_cm: 700, spread_max_cm: 900, height_max_cm: 700,
                                     maturity_years: 20, production_start_year: 5)
    @item = compose_item(palette, "Pommier", "canopy", species)
    @herb = compose_item(palette, "Consoude", "herbaceous", nil)
  end

  def compose_item(palette, name, strata, species)
    variety = species ? Plant::Variety.create!(species: species, latin_name: "#{species.latin_name} 'type'") : nil
    Recording.compose!(bucket: @design, creator: @user, parent: palette, title: name,
                       recordable: PaletteItem.new(name: name, common_name: name, strata: strata,
                                                   quantity: 10, unit_price_cents: 0,
                                                   variety: variety, status: "validated")).recordable
  end

  def compose_patch(vertices, items)
    recording = Recording.compose!(bucket: @design, creator: @user, parent: @concept_recording, title: "Verger",
                                   recordable: Patch.new(name: "Verger", color: "#5b5781", state: "validated",
                                                         vertices: vertices))
    items.each do |item, quantity|
      Recording.compose!(bucket: @design, creator: @user, parent: recording, title: item.display_name,
                         recordable: PatchItem.new(palette_item_id: item.id, quantity: quantity))
    end
    recording
  end

  def scene_for(patch_recordings, horizon: 15)
    items_by_patch = Recording.active.where(parent_id: patch_recordings.map(&:id), recordable_type: "PatchItem")
                              .preload(recordable: :palette_item).group_by(&:parent_id)
    TemporalScene.new(concept: @concept, patch_recordings: patch_recordings,
                      items_by_patch: items_by_patch, horizon: horizon)
  end

  # Un carré d'un quart de la scène = 250 m² (40 × 25 / 4).
  QUARTER_HOUR = [ [ 0.0, 0.0 ], [ 0.5, 0.0 ], [ 0.5, 0.5 ], [ 0.0, 0.5 ] ].freeze

  test "les images couvrent l'horizon au pas de 0,25 an" do
    scene = scene_for([ compose_patch(QUARTER_HOUR, [ [ @item, 10 ] ]) ], horizon: 10)
    payload = scene.to_payload

    assert_equal 10, payload[:horizon]
    assert_equal 41, payload[:frames].size, "0 → 10 ans au pas de 0,25 = 41 images"
    assert_equal 0.0, payload[:frames].first
    assert_equal 10.0, payload[:frames].last
    # Chaque série a EXACTEMENT une valeur par image — sinon la vue lit à côté.
    assert_equal payload[:frames].size, payload[:global_cover].size
    assert_equal payload[:frames].size, payload[:shading].size
    assert_equal payload[:frames].size, payload[:production_reached].size
    assert_equal payload[:frames].size, payload[:patches].first[:cover].size
    assert_equal payload[:frames].size, payload[:strata_fill]["canopy"].size
  end

  test "un horizon hors des trois valeurs du PRD retombe sur 15 ans" do
    assert_equal 15, scene_for([], horizon: 42).horizon
    assert_equal 25, scene_for([], horizon: 25).horizon
  end

  test "le couvert part de zéro et grandit avec les années" do
    scene = scene_for([ compose_patch(QUARTER_HOUR, [ [ @item, 10 ] ]) ], horizon: 25)
    payload = scene.to_payload

    assert_equal 0, payload[:global_cover].first, "un jardin planté hier ne couvre rien"
    assert_operator payload[:global_cover].last, :>, payload[:global_cover][20]
    payload[:global_cover].each_cons(2) { |a, b| assert_operator b, :>=, a, "le couvert ne recule jamais" }
    # 10 pommiers sur 250 m² = 0,04/m² ; envergure adulte 8 m ⇒ r=4 m
    # 1 − exp(−0,04 × π × 16) = 0,865 → 87 %
    assert_equal 87, payload[:global_cover].last
  end

  test "chaque patch porte son état en mots, aux bornes du PRD" do
    scene = scene_for([ compose_patch(QUARTER_HOUR, [ [ @item, 10 ] ]) ], horizon: 25)
    patch = scene.to_payload[:patches].first

    assert_equal "open", patch[:state].first
    assert_equal "closed", patch[:state].last
    assert_equal 250.0, patch[:area_m2]
    assert_equal "Verger", patch[:name]
  end

  test "la frise liste chaque espèce UNE fois, à sa première année de production" do
    other = compose_patch(QUARTER_HOUR, [ [ @item, 4 ] ])
    first = compose_patch(QUARTER_HOUR, [ [ @item, 6 ], [ @herb, 30 ] ])
    payload = scene_for([ first, other ], horizon: 15).to_payload

    years = payload[:milestones].map { |m| m[:year] }
    assert_equal years.sort, years, "la frise est chronologique"
    apple_tree = payload[:milestones].find { |m| m[:species].include?("Pommier") }
    assert_equal 5, apple_tree[:year], "l'année vient de Planto (production_start_year)"
    assert_equal 1, payload[:milestones].count { |m| m[:species].include?("Pommier") },
      "un pommier planté dans deux patches n'entre en production qu'une fois"
    assert_equal 2, payload[:production_total]
    assert_equal 0, payload[:production_reached].first
    assert_equal 2, payload[:production_reached].last
  end

  test "le remplissage par strate isole chaque étage" do
    payload = scene_for([ compose_patch(QUARTER_HOUR, [ [ @item, 10 ], [ @herb, 100 ] ]) ], horizon: 25).to_payload

    assert_operator payload[:strata_fill]["canopy"].last, :>, 0
    assert_operator payload[:strata_fill]["herbaceous"].last, :>, 0
    assert_equal 0, payload[:strata_fill]["vine"].last, "une strate absente reste à zéro"
    # L'ombrage ne compte QUE les étages du dessus.
    assert_equal payload[:strata_fill]["canopy"].last, payload[:shading].last
  end

  test "sans calage, aucun couvert n'est fabriqué" do
    @concept.update!(width_m: nil, height_m: nil, calibration: {})
    payload = scene_for([ compose_patch(QUARTER_HOUR, [ [ @item, 10 ] ]) ], horizon: 15).to_payload

    assert_equal 0, payload[:global_cover].last, "une surface inconnue ne produit pas un chiffre inventé"
    assert_nil payload[:patches].first[:area_m2]
    assert_nil payload[:scene_width_m], "sans largeur, le client ne dessine aucun disque plutôt qu'un disque faux"
  end

  test "la simulation se déclare indicative dès qu'une valeur est un défaut" do
    payload = scene_for([ compose_patch(QUARTER_HOUR, [ [ @herb, 30 ] ]) ], horizon: 15).to_payload
    assert payload[:indicative], "la consoude n'a pas de données de croissance : défaut de strate"

    full = scene_for([ compose_patch(QUARTER_HOUR, [ [ @item, 10 ] ]) ], horizon: 15).to_payload
    assert_not full[:indicative], "le pommier porte ses deux valeurs : rien n'est supposé"
  end

  test "la coupe dédoublonne les espèces et se borne" do
    payload = scene_for([ compose_patch(QUARTER_HOUR, [ [ @item, 10 ] ]), compose_patch(QUARTER_HOUR, [ [ @item, 5 ] ]) ], horizon: 15).to_payload

    assert_equal 1, payload[:profile].size, "une espèce plantée deux fois n'est dessinée qu'une fois"
    assert_equal 7.0, payload[:profile].first[:height_m]
    assert_equal 7, payload[:max_height_m]
    assert_equal 40.0, payload[:scene_width_m], "les disques s'échelonnent sur la largeur RÉELLE de la scène"
  end

  test "une espèce sans hauteur mesurée entre quand même dans la coupe" do
    payload = scene_for([ compose_patch(QUARTER_HOUR, [ [ @herb, 30 ] ]) ], horizon: 15).to_payload

    assert_equal 1, payload[:profile].size, "la consoude n'a pas de hauteur au catalogue : défaut de strate"
    assert_in_delta 0.8, payload[:profile].first[:height_m], 0.001
    assert payload[:indicative], "et la simulation le déclare"
  end

  test "un patch vide ne casse rien" do
    payload = scene_for([ compose_patch(QUARTER_HOUR, []) ], horizon: 15).to_payload
    assert_equal 0, payload[:global_cover].last
    assert_empty payload[:milestones]
    assert_empty payload[:profile]
  end
end
