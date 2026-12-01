require "test_helper"

# 7b.4-V1.x T2 (ISC-517) — l'import legacy de « l'amont » : analyse de site,
# méthodologie (+ ses formulaires d'analyse), entrevue, notes de terrain,
# échantillons de sol. Les lignes sont synthétiques mais MOULÉES SUR LE SCHÉMA
# LEGACY RÉEL (`~/code/terranova/db/schema.rb`) — le snapshot de dév ne contient
# pas ces tables, seul le schéma fait foi.
class ConceptioUpstreamImporterTest < ActiveSupport::TestCase
  LEGACY_CREATED = Time.zone.parse("2024-03-01 09:00")
  LEGACY_UPDATED = Time.zone.parse("2024-06-01 09:00")

  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
  end

  def importer = Legacy::ConceptioImporter.new(hub: @hub, creator: @creator)

  def project_row = { id: 1, name: "Jardin-forêt Dupont", status: "active", phase: "design",
                      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }

  def site_analysis_row(overrides = {})
    { id: 1, project_id: 1,
      climate: { "temperature" => "-8 à 34 °C", "rain" => "820 mm/an" },
      microclimate: {}, geomorphology: { "slope" => "4 %" }, water: { "network" => "réseau en limite ouest" },
      soil: { "texture" => "limon sableux", "ph" => "6,4" }, vegetation: { "existing_flora" => "haie de charmes" },
      buildings: {}, access_data: { "road_access" => "chemin agricole" },
      zoning: { "categories" => [ "zone_agricole" ] }, aesthetics: {}, socio_economic: {},
      client_observations: { "expectations" => "nourrir la famille" },
      client_photos: [ "https://photos.app/1.jpg" ], client_usage_map: [ { "zone" => "potager" } ],
      water_access: true, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def methodology_row(overrides = {})
    { id: 1, project_id: 1, node_key: "observation/releve/analyse-de-sol", status: "done",
      notes: "Prélevé le 3 mars", created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def analysis_section_row(overrides = {})
    { id: 1, project_id: 1, node_key: "analyse-evaluation/tri-des-donnees",
      data: { "porteur" => "famille de 4", "projet" => "verger nourricier" },
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def interview_row(overrides = {})
    { id: 1, project_id: 1, responses: { "motivations" => "nourrir la famille", "inconnue_legacy" => "à garder" },
      notes: "2 h sur place", created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def observation_row(overrides = {})
    { id: 1, project_id: 1, body: "La haie retient le vent d'ouest", captured_at: LEGACY_UPDATED,
      latitude: 50.3281, longitude: 4.8801, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def soil_row(overrides = {})
    { id: 1, project_id: 1, depth_cm: 30, lab_status: "received", location_label: "Haut de la prairie",
      pollutant_flag: true, results: { "ph" => "6,4" }, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def run_all(**overrides)
    importer.run(**{ projects: [ project_row ], site_analyses: [ site_analysis_row ],
                     methodology_items: [ methodology_row ], analysis_sections: [ analysis_section_row ],
                     interviews: [ interview_row ], observation_notes: [ observation_row ],
                     soil_samples: [ soil_row ] }.merge(overrides))
  end

  test "l'amont s'importe en entier et se rejoue sans rien créer" do
    run_all
    project = LegacyRef.for("design_projects", 1).new_record
    assert_equal 1, SiteAnalysis.count
    assert_equal 2, MethodologyItem.count # le nœud coché + le nœud porteur des données
    assert_equal 1, Interview.count
    assert_equal 1, ObservationNote.count
    assert_equal 1, SoilSample.count

    analysis = SiteAnalysis.first
    assert_equal "820 mm/an", analysis.field("climate", "rain")
    assert_equal "limon sableux", analysis.field("soil", "texture")
    assert_equal [ "zone_agricole" ], analysis.zoning_categories
    assert_equal "nourrir la famille", analysis.field("client_observations", "expectations")
    assert analysis.water_access
    assert_equal({ "legacy_client_photos" => [ "https://photos.app/1.jpg" ],
                   "legacy_client_usage_map" => [ { "zone" => "potager" } ] },
                 analysis.legacy_client_collections,
                 "les collections du porteur ne se perdent pas en chemin")

    coche = MethodologyItem.find_by(node_key: "observation/releve/analyse-de-sol")
    assert_equal [ "done", "Prélevé le 3 mars" ], [ coche.status, coche.notes ]
    donnees = MethodologyItem.find_by(node_key: "analyse-evaluation/tri-des-donnees")
    assert_equal "famille de 4", donnees.data["porteur"]
    assert_equal "todo", donnees.status, "une donnée saisie ne prouve pas que le point est terminé"

    assert_equal "à garder", Interview.first.responses["inconnue_legacy"],
      "une réponse hors trame reste dans la donnée — c'est la parole du porteur"
    assert ObservationNote.first.located?
    assert SoilSample.first.pollutant_flag?, "le drapeau polluant traverse l'import intact"
    assert_equal "6,4", SoilSample.first.result("ph")

    # Tout est rattaché au bon projet, par la spine.
    %w[SiteAnalysis MethodologyItem Interview ObservationNote SoilSample].each do |type|
      assert project.recordings.active.where(recordable_type: type).any?, "#{type} doit vivre dans le projet"
    end

    # REJEU — l'invariant qui compte : zéro création.
    assert_no_difference [ "SiteAnalysis.count", "MethodologyItem.count", "Interview.count",
                           "ObservationNote.count", "SoilSample.count", "Recording.count" ] do
      run_all
    end
  end

  test "un nœud de trame déprécié est compté, jamais posé en base" do
    recap = run_all(methodology_items: [ methodology_row(node_key: "observation/rituel-oublie") ],
                    analysis_sections: [ analysis_section_row(node_key: "etape/disparue") ])

    assert_equal 0, MethodologyItem.count
    assert_equal({ "observation/rituel-oublie" => 1, "etape/disparue" => 1 }, recap[:unknown_methodology_nodes])
  end

  test "les données d'analyse enrichissent un nœud déjà coché plutôt que d'en poser un second" do
    run_all(analysis_sections: [ analysis_section_row(node_key: "observation/releve") ],
            methodology_items: [ methodology_row(node_key: "observation/releve") ])

    assert_equal 1, MethodologyItem.count
    item = MethodologyItem.first
    assert_equal "done", item.status
    assert_equal "famille de 4", item.data["porteur"]
  end

  test "une note sans corps est skippée, une demi-coordonnée perd le point mais garde le texte" do
    run_all(observation_notes: [ observation_row(id: 1, body: "  "),
                                 observation_row(id: 2, body: "Sol tassé", longitude: nil) ])

    assert_equal 1, ObservationNote.count
    note = ObservationNote.first
    assert_equal "Sol tassé", note.body
    assert_not note.located?, "une coordonnée seule ne veut rien dire — le texte survit quand même"
  end

  test "une profondeur aberrante n'échoue pas la ligne, elle la perd" do
    run_all(soil_samples: [ soil_row(depth_cm: 9000) ])

    assert_equal 1, SoilSample.count
    assert_nil SoilSample.first.depth_cm
    assert SoilSample.first.pollutant_flag?
  end

  test "l'amont d'un projet non importé est différé, pas perdu" do
    importer.run(site_analyses: [ site_analysis_row(project_id: 999) ],
                 soil_samples: [ soil_row(project_id: 999) ])

    assert_equal 0, SiteAnalysis.count
    assert LegacyUnresolvedRef.where(target_table: "design_projects", target_legacy_id: "999").any?,
      "une FK non résolue se garde pour le rejeu (healing), elle ne se jette pas"
  end

  test "les JSONB arrivant en chaîne (driver) sont normalisés" do
    run_all(site_analyses: [ site_analysis_row(climate: '{"rain":"820 mm/an"}', client_photos: '["a.jpg"]') ],
            interviews: [ interview_row(responses: '{"motivations":"nourrir"}') ],
            soil_samples: [ soil_row(results: '{"ph":"6,4"}') ])

    assert_equal "820 mm/an", SiteAnalysis.first.field("climate", "rain")
    assert_equal [ "a.jpg" ], SiteAnalysis.first.legacy_client_collections["legacy_client_photos"]
    assert_equal "nourrir", Interview.first.responses["motivations"]
    assert_equal "6,4", SoilSample.first.result("ph")
  end

  # ── T3 (D7) — les devis, la seule table de l'amont qui porte de la matière ──
  def quote_row(overrides = {})
    { id: 1, project_id: 1, title: "Verger Dupont", version: 2, status: "envoyé",
      subtotal: 4_000.00, vat_rate: 21, vat_amount: 840.00, total: 4_840.00,
      sent_at: Date.new(2024, 5, 2), accepted_at: nil, valid_until: Date.new(2024, 6, 30),
      client_comment: "OK pour la phase 1", created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def quote_line_row(overrides = {})
    { id: 1, quote_id: 1, description: "Fourniture de plants", quantity: 10, unit: "plant",
      unit_price: 12.50, total: 125.00, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  test "un devis legacy SANS ses lignes garde ses montants d'origine, et le dit" do
    importer.run(projects: [ project_row ], quotes: [ quote_row ])

    quote = Quote.first
    assert_equal 2, quote.version
    assert_equal "sent", quote.status
    assert_equal Date.new(2024, 5, 2), quote.sent_on
    assert_equal "Verger Dupont", quote.recording.title, "le titre vit sur la spine"
    assert quote.from_legacy_amounts?, "sans lignes, les montants viennent du legacy — l'écran doit le dire"
    assert_equal 400_000, quote.subtotal_cents
    assert_equal 84_000, quote.vat_cents
    assert_equal 484_000, quote.total_cents
  end

  test "dès qu'une ligne existe, elle fait foi et le repli legacy s'efface" do
    importer.run(projects: [ project_row ], quotes: [ quote_row ], quote_lines: [ quote_line_row ])

    quote = Quote.first
    assert_equal 1, quote.lines.size
    assert_not quote.from_legacy_amounts?
    assert_equal 12_500, quote.subtotal_cents, "10 × 12,50 € — la ligne fait foi, pas le total legacy"
    assert_equal 2_625, quote.vat_cents
  end

  test "un devis accepté au legacy arrive accepté ; le rejeu ne duplique rien" do
    importer.run(projects: [ project_row ],
                 quotes: [ quote_row(status: "brouillon", accepted_at: Date.new(2024, 6, 1)) ],
                 quote_lines: [ quote_line_row ])
    assert_equal "accepted", Quote.first.status

    assert_no_difference [ "Quote.count", "QuoteLine.count", "Recording.count" ] do
      importer.run(projects: [ project_row ],
                   quotes: [ quote_row(status: "brouillon", accepted_at: Date.new(2024, 6, 1)) ],
                   quote_lines: [ quote_line_row ])
    end
  end

  test "un taux de TVA hors grille du hub retombe sur 21 sans perdre le montant d'origine" do
    importer.run(projects: [ project_row ], quotes: [ quote_row(vat_rate: 19) ])

    quote = Quote.first
    assert_equal "21", quote.vat_rate
    assert_equal 400_000, quote.subtotal_cents
    assert_equal 84_000, quote.vat_cents, "la TVA affichée reste celle du legacy tant qu'il n'y a pas de lignes"
  end

  # ── T4 (D8) — le porteur et ce qu'il a écrit ───────────────────────────────
  def contact_for_project
    hub = @hub
    contact = Contact.create!(hub: hub, kind: "person", first_name: "Camille", last_name: "Dupont",
                              email: "camille.legacy@example.com")
    LegacyRef.create!(legacy_table: "contacts", legacy_id: "77", new_record: contact)
    contact
  end

  def project_client_row(overrides = {})
    { id: 1, project_id: 1, contact_id: 77, is_primary: true, position: 0,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  test "le porteur legacy devient un ProjectHolder, et le rejeu ne duplique rien" do
    contact = contact_for_project
    importer.run(projects: [ project_row ], project_clients: [ project_client_row ])

    holder = ProjectHolder.first
    assert_equal contact.id, holder.contact_id
    assert holder.primary
    assert_equal LegacyRef.for("design_projects", 1).new_record.id, holder.project_id

    assert_no_difference -> { ProjectHolder.count } do
      importer.run(projects: [ project_row ], project_clients: [ project_client_row ])
    end
  end

  test "un porteur dont le contact n'est pas encore importé est différé, pas perdu" do
    importer.run(projects: [ project_row ], project_clients: [ project_client_row ])

    assert_equal 0, ProjectHolder.count
    assert LegacyUnresolvedRef.where(target_table: "contacts", target_legacy_id: "77").any?
  end

  test "une contribution VIDE ne crée rien — pas même une analyse" do
    importer.run(projects: [ project_row ],
                 client_contributions: [ { id: 1, project_id: 1, terrain_questionnaire: {}, wishlist: [],
                                           plant_journal: nil, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ])

    assert_equal 0, SiteAnalysis.count, "35 coquilles vides en prod ne doivent pas produire 35 analyses"
  end

  test "une contribution PLEINE atterrit dans l'analyse, aplatie en texte lisible" do
    importer.run(projects: [ project_row ],
                 client_contributions: [ { id: 1, project_id: 1,
                                           terrain_questionnaire: { "sol" => "argileux", "eau" => "puits" },
                                           wishlist: [ "cerisier", "framboises" ],
                                           plant_journal: {},
                                           created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ])

    analysis = SiteAnalysis.first
    assert_equal "sol : argileux\neau : puits", analysis.field("client_observations", "expectations")
    assert_equal "· cerisier\n· framboises", analysis.field("client_observations", "wishlist")
  end
end
