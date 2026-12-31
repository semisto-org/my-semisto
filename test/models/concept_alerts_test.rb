require "test_helper"

# 7b.4-V1 T3 (ISC-494) — le moteur d'alertes de cohérence : règles Échelle,
# Statut et Densité conformes au PRD §6.12 (messages canoniques, bornes de
# plage incluses), niveaux ordonnés, pire niveau par patch.
class ConceptAlertsTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @design = Project.create!(hub: hubs(:wallonie), name: "Design alertes", kind: "design", creator: @user, access: "all_access")
    # Scène calée 10 m × 10 m : un patch plein écran fait exactement 100 m².
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    @patch_rec = compose_patch(name: "Verger", state: "validated")
  end

  def compose_patch(name:, state: "sketch")
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: Patch.new(name:, state:, vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ], [ 0, 1 ] ]),
                       title: name)
  end

  def compose_item(strata:, quantity:, status: "validated", target_density: nil)
    palette_item = Recording.compose!(bucket: @design, creator: @user,
                                      recordable: PaletteItem.new(name: "Specimen #{SecureRandom.hex(2)}", strata:, status:, target_density:),
                                      title: "Specimen").recordable
    Recording.compose!(bucket: @design, creator: @user, parent: @patch_rec,
                       recordable: PatchItem.new(palette_item:, quantity:), title: nil)
  end

  def items_of_patch
    @patch_rec.children.active.where(recordable_type: "PatchItem").preload(recordable: :palette_item).to_a
  end

  def engine(patches: [ @patch_rec ], items: nil)
    ConceptAlerts.new(concept: @scene.recordable.reload, patches: patches,
                      items_by_patch: { @patch_rec.id => items || items_of_patch })
  end

  test "a healthy validated patch raises no alert" do
    compose_item(strata: "herbaceous", quantity: 100) # 1/m², plage 0,3–3
    assert_empty engine.alerts
    assert_nil engine.worst_for(@patch_rec.id)
  end

  test "an uncalibrated scene raises the canonical scale warning per patch" do
    @scene.recordable.update!(width_m: nil, height_m: nil)
    alerts = engine.alerts
    assert_equal [ [ "warning", "scale" ] ], alerts.map { |a| [ a.level, a.rule ] }
    assert_equal "Surface non calée à l'échelle : quantités non fiables.", alerts.first.message
  end

  # La plage décrit une STRATE. Trois espèces herbacées qui totalisent la borne
  # basse composent une strate saine — l'ancienne règle, qui jugeait chaque
  # ligne, en condamnait les trois.
  test "the range is judged on the strata total, not species by species — bounds included" do
    compose_item(strata: "herbaceous", quantity: 10)
    compose_item(strata: "herbaceous", quantity: 10)
    compose_item(strata: "herbaceous", quantity: 10) # total 0,3/m² = borne basse → dedans
    assert_empty engine.alerts.select { |a| a.rule == "density" }

    compose_item(strata: "herbaceous", quantity: 270) # total 3/m² = borne haute → dedans
    assert_empty engine.alerts.select { |a| a.rule == "density" }
  end

  test "a strata below its range warns once, naming the strata" do
    compose_item(strata: "herbaceous", quantity: 10) # 0,1/m² → sous 0,3
    alerts = engine.alerts.select { |a| a.rule == "density" }
    assert_equal 1, alerts.size
    assert_equal "warning", alerts.first.level
    assert_equal "Strate Herbacée : 0,1/m² sur ce patch, sous la plage 0,3–3.", alerts.first.message
  end

  # Le défaut symétrique de l'ancienne règle : une strate réellement surdensifiée
  # passait inaperçue dès qu'elle se répartissait sur deux espèces.
  test "two species that together overshoot the ceiling raise one strata warning" do
    compose_item(strata: "herbaceous", quantity: 170)
    compose_item(strata: "herbaceous", quantity: 170) # total 3,4/m² → au-dessus de 3
    alerts = engine.alerts.select { |a| a.rule == "density" }
    assert_equal [ "Strate Herbacée : 3,4/m² sur ce patch, au-dessus de la plage 0,3–3." ], alerts.map(&:message)
  end

  # Une espèce qui dépasse le plafond à elle seule est la ligne à corriger : on
  # la nomme, et on ne redit pas la même chose au niveau de la strate.
  test "a single species above the ceiling is named, and does not double the strata alert" do
    greedy = compose_item(strata: "herbaceous", quantity: 400) # 4/m² → au-dessus de 3
    alerts = engine.alerts.select { |a| a.rule == "density" }
    assert_equal 1, alerts.size
    assert_equal "#{greedy.recordable.palette_item.display_name} : 4/m² pour ce seul specimen, " \
                 "au-dessus de la plage 0,3–3 (Herbacée).", alerts.first.message
  end

  # « 0,01/m² hors plage 0,01–0,1 » : deux décimales faisaient tomber la valeur
  # pile sur la borne qu'elle violait, et le message se contredisait.
  test "the printed density never lands inside the printed range" do
    @scene.recordable.update!(width_m: 11.3, height_m: 10) # 113 m²
    compose_item(strata: "canopy", quantity: 1) # 0,00885/m² → sous 0,01
    alerts = engine.alerts.select { |a| a.rule == "density" }
    assert_equal "Strate Canopée : 0,009/m² sur ce patch, sous la plage 0,01–0,1.", alerts.first.message
  end

  # Le drapeau « polluant » est, de l'aveu du modèle, la seule donnée qui peut
  # arrêter un jardin-forêt nourricier. Il ne peut pas rester sur son onglet
  # d'analyse pendant qu'on compose trois cents comestibles ailleurs.
  test "a soil sample flagged as polluted raises a blocking project alert" do
    compose_item(strata: "herbaceous", quantity: 100)
    healthy = SoilSample.new(location_label: "Haut de parcelle", depth_cm: 30, lab_status: "received")
    polluted = SoilSample.new(location_label: "Bord de voirie", depth_cm: 30, lab_status: "received",
                            pollutant_flag: true)

    assert_empty engine.alerts.select { |a| a.rule == "soil" }

    the_engine = ConceptAlerts.new(concept: @scene.recordable.reload, patches: [ @patch_rec ],
                               items_by_patch: { @patch_rec.id => items_of_patch },
                               soil_samples: [ healthy, polluted ])
    alerts = the_engine.alerts.select { |a| a.rule == "soil" }
    assert_equal 1, alerts.size, "seul l'échantillon marqué parle"
    assert_equal "blocking", alerts.first.level
    assert_equal "Sol suspecté pollué : Bord de voirie (résultats reçus). À lever avant de planter du comestible.",
                 alerts.first.message

    # C'est une alerte de PROJET : elle ne colle pas sa pastille sur un patch.
    assert_nil alerts.first.patch_recording
    assert_nil the_engine.worst_for(@patch_rec.id)
    assert_equal alerts, the_engine.project_alerts
    assert_equal 1, the_engine.counts["blocking"]
  end

  test "a zero-quantity line and a strata without range stay silent" do
    compose_item(strata: "herbaceous", quantity: 0)
    compose_item(strata: "aquatic", quantity: 5000)
    assert_empty engine.alerts.select { |a| a.rule == "density" }
  end

  test "statuses in a validated patch: discarded blocks, proposed warns, validated passes" do
    ok = compose_item(strata: "herbaceous", quantity: 50, status: "validated")
    proposed = compose_item(strata: "herbaceous", quantity: 50, status: "proposed")
    discarded = compose_item(strata: "herbaceous", quantity: 50, status: "discarded")

    alerts = engine.alerts.select { |a| a.rule == "status" }
    assert_equal 2, alerts.size
    blocking = alerts.find { |a| a.level == "blocking" }
    warning = alerts.find { |a| a.level == "warning" }
    assert_equal "#{discarded.recordable.palette_item.display_name} est écarté dans un patch validé.", blocking.message
    assert_equal "#{proposed.recordable.palette_item.display_name} est seulement proposé dans un patch validé.", warning.message
    assert_not alerts.any? { |a| a.message.include?(ok.recordable.palette_item.display_name) }
    assert_equal "blocking", engine.worst_for(@patch_rec.id)
  end

  test "a sketch patch never raises status alerts" do
    @patch_rec.recordable.update!(state: "sketch")
    compose_item(strata: "herbaceous", quantity: 50, status: "discarded")
    assert_empty engine.alerts.select { |a| a.rule == "status" }
  end

  test "the supply rule reads real lots — out blocks, on order informs, no data stays silent (T8a)" do
    line = compose_item(strata: "shrub", quantity: 50)
    palette_item = line.recordable.palette_item
    entry_out = NurseryAvailability::Entry.new(status: "out", quantity: 0, fresh_at: Time.current)
    e = ConceptAlerts.new(concept: @scene.recordable.reload, patches: [ @patch_rec ],
                          items_by_patch: { @patch_rec.id => [ line ] },
                          availability: { palette_item.id => entry_out })
    supply = e.alerts.select { |a| a.rule == "supply" }
    assert_equal [ "blocking" ], supply.map(&:level)
    assert_equal "#{palette_item.display_name} est en rupture à la pépinière.", supply.first.message

    entry_order = NurseryAvailability::Entry.new(status: "on_order", quantity: 0, fresh_at: Time.current)
    e2 = ConceptAlerts.new(concept: @scene.recordable.reload, patches: [ @patch_rec ],
                           items_by_patch: { @patch_rec.id => [ line ] },
                           availability: { palette_item.id => entry_order })
    assert_equal [ [ "info", "#{palette_item.display_name} est sur commande : délai à prévoir." ] ],
                 e2.alerts.select { |a| a.rule == "supply" }.map { |a| [ a.level, a.message ] }

    assert_empty engine.alerts.select { |a| a.rule == "supply" }, "sans données pépinière : silence"
  end

  test "alerts sort blocking first and counts group by level" do
    compose_item(strata: "herbaceous", quantity: 400, status: "discarded") # blocking (statut) + warning (densité 4/m²)
    e = engine
    assert_equal "blocking", e.alerts.first.level
    assert_equal({ "blocking" => 1, "warning" => 1 }, e.counts)
  end

  # ── V1.x T7 (ISC-528) — la règle Appro sur le STOCK RÉEL ───────────────────
  #
  # Ce que ces tests tiennent : le moteur ne crie que sur des données, il ne
  # remplace jamais tout seul, et chacun des quatre cas porte SON message.
  def available(status:, quantity: 0, price_cents: nil)
    NurseryAvailability::Entry.new(status: status, quantity: quantity,
                                   fresh_at: Time.current, price_cents: price_cents)
  end

  def engine_with(entry, items: nil)
    items ||= @patch_rec.children.active.where(recordable_type: "PatchItem").preload(recordable: :palette_item).to_a
    item_id = items.first.recordable.palette_item_id
    ConceptAlerts.new(concept: @scene.recordable.reload, patches: [ @patch_rec ],
                      items_by_patch: { @patch_rec.id => items }, availability: { item_id => entry })
  end

  test "une rupture bloque et propose un remplaçant" do
    compose_item(strata: "shrub", quantity: 100)
    alerts = engine_with(available(status: "out")).alerts.select { |a| a.rule == "supply" }

    assert_equal 1, alerts.size
    assert_equal "blocking", alerts.first.level
    assert_match(/en rupture à la pépinière/, alerts.first.message)
    assert alerts.first.substitute_for, "une rupture se résout en changeant de plante — l'écran doit pouvoir le proposer"
  end

  test "un sur commande informe sans bloquer" do
    compose_item(strata: "shrub", quantity: 100)
    alerts = engine_with(available(status: "on_order")).alerts.select { |a| a.rule == "supply" }

    assert_equal [ "info" ], alerts.map(&:level)
    assert_match(/sur commande/, alerts.first.message)
  end

  test "composer plus que le stock disponible avertit, avec les deux nombres" do
    compose_item(strata: "shrub", quantity: 100)
    alerts = engine_with(available(status: "in_stock", quantity: 40)).alerts.select { |a| a.rule == "supply" }

    assert_equal [ "warning" ], alerts.map(&:level)
    assert_equal "Specimen : 100 composés pour 40 en stock à la pépinière.",
                 alerts.first.message.sub(/Specimen \w+/, "Specimen")
    assert alerts.first.substitute_for
  end

  test "assez de stock ne dit rien" do
    compose_item(strata: "shrub", quantity: 40)
    assert_empty engine_with(available(status: "in_stock", quantity: 100)).alerts.select { |a| a.rule == "supply" }
  end

  test "un prix qui a bougé depuis la saisie avertit, sans proposer de remplaçant" do
    recording = compose_item(strata: "shrub", quantity: 10)
    recording.recordable.palette_item.update!(unit_price_cents: 800)
    alerts = engine_with(available(status: "in_stock", quantity: 100, price_cents: 950)).alerts.select { |a| a.rule == "supply" }

    assert_equal [ "warning" ], alerts.map(&:level)
    assert_match(/de 8,00 € à 9,50 €/, alerts.first.message)
    assert_nil alerts.first.substitute_for, "changer de plante ne règle pas un changement de prix"
  end

  test "un prix inchangé, ou inconnu d'un côté, ne dit rien" do
    recording = compose_item(strata: "shrub", quantity: 10)
    recording.recordable.palette_item.update!(unit_price_cents: 800)

    assert_empty engine_with(available(status: "in_stock", quantity: 100, price_cents: 800)).alerts.select { |a| a.rule == "supply" }
    assert_empty engine_with(available(status: "in_stock", quantity: 100, price_cents: nil)).alerts.select { |a| a.rule == "supply" }

    recording.recordable.palette_item.update!(unit_price_cents: 0)
    assert_empty engine_with(available(status: "in_stock", quantity: 100, price_cents: 950)).alerts.select { |a| a.rule == "supply" },
      "un item jamais chiffré n'a pas de prix qui aurait changé"
  end

  test "sans donnée de stock, le moteur se tait" do
    compose_item(strata: "shrub", quantity: 100)
    assert_empty engine.alerts.select { |a| a.rule == "supply" },
      "un item sans lot connu n'est pas une rupture — c'est une absence d'information"
  end
end
