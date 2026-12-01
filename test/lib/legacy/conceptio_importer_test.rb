require "test_helper"

# Phase 7b — Legacy::ConceptioImporter + sous-importeurs Legacy::Conceptio::*.
# Données legacy SYNTHÉTIQUES inline (pas de fixtures dédiées) : chaque `row`
# imite une ligne du snapshot prod (mêmes noms de colonnes). Le hub cible est
# hubs(:wallonie), le creator users(:one) — comme academy_importer_test.
class LegacyConceptioImporterTest < ActiveSupport::TestCase
  LEGACY_CREATED = Time.zone.parse("2023-05-10 09:30:00")
  LEGACY_UPDATED = Time.zone.parse("2024-11-02 17:45:00")

  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
  end

  # `member_email_overrides: {}` par défaut — les tests restent hermétiques au
  # fichier Reference/StructurelMemberMap.yml, que la classe lit en production.
  def importer(member_overrides: {}, member_email_overrides: {})
    Legacy::ConceptioImporter.new(hub: @hub, creator: @creator,
                                  member_overrides: member_overrides,
                                  member_email_overrides: member_email_overrides)
  end

  # --- Lignes legacy synthétiques ------------------------------------------

  def project_row(overrides = {})
    { id: 1, name: "Jardin-forêt Dupont", status: "active", phase: "offre",
      notes: "Terrain argileux, sud", start_date: Date.new(2024, 3, 1),
      google_photos_url: "https://photos.app/abc", city: "Yvoir",
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def palette_row(overrides = {}) = { id: 1, project_id: 1, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)

  def item_row(overrides = {})
    { id: 1, palette_id: 1, species_id: "595", species_name: "Malus domestica",
      variety_id: "249", variety_name: "Mentine Rousseau", common_name: "Pommier",
      layer: "ground-cover", quantity: 2, unit_price: 12.5,
      harvest_months: [ "Juillet", "Août" ], harvest_products: [ "Fruits", "Bois" ],
      notes: "", created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def plan_row(overrides = {}) = { id: 1, project_id: 1, image_url: "https://files/plan.png", layout: "split-3-4-1-4" }.merge(overrides)

  def marker_row(overrides = {})
    { id: 1, planting_plan_id: 1, palette_item_id: 1, number: 3,
      species_name: "Malus domestica", x: 0.3098, y: 0.1798, diameter_cm: 250,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def document_row(overrides = {})
    { id: 1, project_id: 1, name: "Analyse de sol", category: "Analyse", phase: "",
      size: 0, uploaded_by: "team", uploaded_at: LEGACY_CREATED,
      url: "https://notion.so/abc123", created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def meeting_row(overrides = {})
    { id: 1, project_id: 1, title: "Interview des porteurs", location: "Crupet",
      starts_at: Time.zone.parse("2023-11-15 10:00:00"), duration_minutes: 90 }.merge(overrides)
  end

  def team_member_row(overrides = {})
    { id: 1, project_id: 1, member_id: "26", member_name: "Eric Renaux",
      role: "designer", is_paid: true, assigned_at: LEGACY_CREATED,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def timesheet_row(overrides = {})
    { id: 1, project_id: 1, member_id: "26", member_name: "Eric Renaux",
      date: Date.new(2024, 4, 2), hours: 3.5, mode: "billed", billed: false,
      details: "Relevé terrain", notes: "", phase: "Design", travel_km: 0,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def annotation_row(overrides = {})
    { id: 1, document_id: 1, project_id: 1, author_id: "26", author_name: "Eric Renaux",
      author_type: "team", content: "Analyse à refaire côté nord", resolved: false,
      x: 0.4, y: 0.6, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  # --- Aides ----------------------------------------------------------------

  def project_for(id) = LegacyRef.for("design_projects", id)&.new_record

  # Member legacy #26 avec accès Terranova (Member + User), lié via LegacyRef —
  # comme après le run legacy:identity.
  def create_linked_member!(legacy_id: 26, name: "Eric Renaux", email: "eric@example.org", with_user: true)
    member = Member.create!(name: name, email: email, locale: "fr")
    member.promote_to_user!(password: "mot-de-passe-costaud") if with_user
    LegacyRef.link!("members", legacy_id, member)
    member
  end

  def create_linked_variety!(legacy_id: 249, latin_name: "Malus domestica 'Mentine Rousseau'")
    variety = Plant::Variety.create!(latin_name: latin_name)
    LegacyRef.link!("plant_varieties", legacy_id, variety)
    variety
  end

  def full_args
    { projects: [ project_row ], palettes: [ palette_row ], palette_items: [ item_row ],
      plans: [ plan_row ], markers: [ marker_row ], documents: [ document_row ],
      meetings: [ meeting_row ], team_members: [ team_member_row ], timesheets: [ timesheet_row ],
      annotations: [ annotation_row ] }
  end

  # --- 1. Chaîne complète : création + chaînage via LegacyRef ---------------

  test "importe la chaîne complète et la chaîne via LegacyRef" do
    create_linked_member!
    create_linked_variety!
    importer.run(**full_args)

    # design_project → Project (kind: design) dans le hub, avec ses outils.
    project = project_for(1)
    assert_equal "design", project.kind
    assert_equal "Jardin-forêt Dupont", project.name
    assert_equal @hub, project.hub
    assert_equal "Terrain argileux, sud", project.description.to_plain_text
    assert_equal Date.new(2024, 3, 1), project.starts_on
    assert_equal "https://photos.app/abc", project.photo_album_url
    assert project.time_tracking_enabled?
    %w[palette plan vault schedule reporting].each do |kind|
      assert project.tools.exists?(kind: kind), "outil #{kind} manquant"
    end

    # project_palette → la RACINE de l'outil palette (liée, pas dupliquée).
    palette = LegacyRef.for("design_project_palettes", 1).new_record
    assert_equal project.tools.find_by(kind: "palette").root_recording.recordable, palette
    assert_equal 1, Palette.count

    # palette_item → PaletteItem sous la palette, mappings valeur par valeur.
    item = LegacyRef.for("design_project_palette_items", 1).new_record
    assert_equal "Malus domestica", item.name
    assert_equal "Pommier", item.common_name
    assert_equal "ground_cover", item.strata # tiret legacy → underscore
    assert_equal 2, item.quantity
    assert_equal 1250, item.unit_price_cents
    assert_equal [ 7, 8 ], item.harvest_months # « Juillet », « Août » → 7, 8
    assert_equal "Fruits, Bois", item.products
    assert_equal LegacyRef.for("plant_varieties", 249).new_record.id.to_s, item.external_variety_id
    assert_equal palette.recording, item.recording.parent
    assert_equal project, item.recording.bucket

    # planting_plan → la RACINE de l'outil plan (liée, pas dupliquée).
    plan = LegacyRef.for("design_planting_plans", 1).new_record
    assert_equal project.tools.find_by(kind: "plan").root_recording.recordable, plan
    assert_equal 1, Concept.count

    # plant_marker → PlantMarker sous le plan, pointant le nouvel item.
    marker = LegacyRef.for("design_plant_markers", 1).new_record
    assert_equal [ 3, "Malus domestica", 250 ], [ marker.number, marker.species_name, marker.diameter_cm ]
    assert_equal 30.98, marker.left_pct
    assert_equal item.id, marker.palette_item_id
    assert_equal plan.recording, marker.recording.parent

    # project_document → Document dans Docs & Files, URL conservée dans le corps.
    document = LegacyRef.for("design_project_documents", 1).new_record
    assert_equal "Analyse de sol", document.recording.title
    assert_equal project.tools.find_by(kind: "vault").root_recording, document.recording.parent
    assert_includes document.body.to_s, "https://notion.so/abc123"
    assert_includes document.body.to_s, "Catégorie : Analyse"

    # project_meeting → ScheduleEntry dans le calendrier, fin = début + durée.
    meeting = LegacyRef.for("design_project_meetings", 1).new_record
    assert_equal Time.zone.parse("2023-11-15 10:00:00"), meeting.starts_at
    assert_equal Time.zone.parse("2023-11-15 11:30:00"), meeting.ends_at
    assert_equal "Crupet", meeting.location
    assert_not meeting.all_day
    assert_equal "Interview des porteurs", meeting.recording.title
    assert_equal project.tools.find_by(kind: "schedule").root_recording, meeting.recording.parent

    # team_member → ProjectMembership (Member legacy → User).
    membership = LegacyRef.for("design_team_members", 1).new_record
    assert_equal project, membership.project
    assert_equal LegacyRef.for("members", 26).new_record.user, membership.user

    # project_timesheet → Timesheet composé sur le bucket (sans parent).
    timesheet = LegacyRef.for("design_project_timesheets", 1).new_record
    assert_equal LegacyRef.for("members", 26).new_record.user, timesheet.user
    assert_equal Date.new(2024, 4, 2), timesheet.worked_on
    assert_equal 3.5, timesheet.hours.to_f
    assert timesheet.billable
    assert_equal "Relevé terrain", timesheet.description
    assert_equal "Design", timesheet.phase
    assert_equal project, timesheet.recording.bucket
    assert_nil timesheet.recording.parent

    # annotation → Comment dans le fil du document (T9 ISC-508), auteur réel
    # (author_type team + LegacyRef members) — pas de ligne d'attribution.
    annotation = LegacyRef.for("design_annotations", 1).new_record
    assert_kind_of Comment, annotation
    assert_equal document.recording, annotation.recording.parent
    assert_equal LegacyRef.for("members", 26).new_record.user, annotation.recording.creator
    assert_includes annotation.body.to_plain_text, "Analyse à refaire côté nord"
    assert_not_includes annotation.body.to_plain_text, "Eric Renaux"
  end

  test "timestamps legacy préservés à la création (projet, item, timesheet)" do
    create_linked_member!
    create_linked_variety!
    importer.run(**full_args)

    assert_equal LEGACY_CREATED, project_for(1).created_at
    assert_equal LEGACY_UPDATED, project_for(1).updated_at
    assert_equal LEGACY_CREATED, LegacyRef.for("design_project_palette_items", 1).new_record.created_at
    assert_equal LEGACY_CREATED, LegacyRef.for("design_project_timesheets", 1).new_record.created_at
  end

  test "statut legacy → cycle de vie du bucket : completed/archived → archived, pending → active" do
    importer.run(projects: [ project_row(id: 1, status: "completed"),
                             project_row(id: 2, status: "archived", name: "Deux"),
                             project_row(id: 3, status: "pending", name: "Trois") ])
    assert_equal "archived", project_for(1).status
    assert_equal "archived", project_for(2).status
    assert_equal "active", project_for(3).status
  end

  # --- T9 (ISC-508) : champs design, phases D1/D1bis, calage, annotations ----

  test "phase legacy → design_phase : 1:1, co-gestion ET termine → completed, inconnu → reception" do
    importer.run(projects: [ project_row(id: 1, phase: "offre"),
                             project_row(id: 2, phase: "co-gestion", name: "Deux"),
                             project_row(id: 3, phase: "termine", name: "Trois"),
                             project_row(id: 4, phase: "mise-en-oeuvre", name: "Quatre"),
                             project_row(id: 5, phase: nil, name: "Cinq") ])
    assert_equal "offer", project_for(1).design_phase
    assert_equal "completed", project_for(2).design_phase
    assert_equal "completed", project_for(3).design_phase
    assert_equal "implementation", project_for(4).design_phase
    assert_equal "reception", project_for(5).design_phase
    # Un import n'est pas une entrée de phase (D3) : ni gabarit ni transition.
    assert_equal 0, PhaseTransition.count
    assert_equal 0, Todolist.count
  end

  test "surface, type et nature legacy conservés (D1) ; surface nulle ignorée" do
    importer.run(projects: [ project_row(id: 1, area: 1200, project_type: "prive", kind: "client"),
                             project_row(id: 2, area: 0, project_type: nil, kind: "interne", name: "Deux") ])
    assert_equal 1200.0, project_for(1).design_area_m2.to_f
    assert_equal "prive", project_for(1).design_project_type
    assert_equal "client", project_for(1).design_kind
    assert_nil project_for(2).design_area_m2
    assert_nil project_for(2).design_project_type
    assert_equal "interne", project_for(2).design_kind
  end

  test "scale_data legacy → calibration de la scène (2 points + realWorldCm)" do
    scale = { "point1" => { "x" => 0.1, "y" => 0.5 }, "point2" => { "x" => 0.2, "y" => 0.5 }, "realWorldCm" => 200 }
    importer.run(projects: [ project_row ], plans: [ plan_row(scale_data: scale.to_json) ])

    concept = LegacyRef.for("design_planting_plans", 1).new_record
    assert concept.calibrated?
    # 0.1 de largeur monde (1600) = 160 px pour 2 m → 80 px/m → scène 20 × 11,25 m.
    assert_equal 20.0, concept.width_m
    assert_equal 11.25, concept.height_m
    assert_equal 80.0, concept.px_per_m
    assert_equal [ [ 0.1, 0.5 ], [ 0.2, 0.5 ] ], concept.calibration["points"]
  end

  test "scale_data dégénéré ou absent → scène non calée, import sans erreur" do
    importer.run(projects: [ project_row ],
                 plans: [ plan_row(scale_data: { "point1" => { "x" => 0.1, "y" => 0.5 },
                                                "point2" => { "x" => 0.1, "y" => 0.5 },
                                                "realWorldCm" => 200 }.to_json) ])
    assert_not LegacyRef.for("design_planting_plans", 1).new_record.calibrated?
  end

  test "une scène déjà calée dans la prod vivante n'est jamais réécrite au rejeu" do
    importer.run(projects: [ project_row ], plans: [ plan_row ])
    concept = LegacyRef.for("design_planting_plans", 1).new_record
    concept.calibrate!(ax: 0.0, ay: 0.0, bx: 1.0, by: 0.0, distance_m: 40)

    scale = { "point1" => { "x" => 0.1, "y" => 0.5 }, "point2" => { "x" => 0.2, "y" => 0.5 }, "realWorldCm" => 200 }
    importer.run(projects: [ project_row ], plans: [ plan_row(scale_data: scale.to_json) ])
    assert_equal 40.0, concept.reload.width_m, "le rejeu ne doit pas écraser le calage vivant"
  end

  test "annotation d'un porteur → attribution + statut résolu dans le corps, creator d'import" do
    importer.run(projects: [ project_row ], documents: [ document_row ],
                 annotations: [ annotation_row(author_type: "client", author_name: "Famille Dupont", resolved: true) ])

    annotation = LegacyRef.for("design_annotations", 1).new_record
    assert_equal @creator, annotation.recording.creator
    body = annotation.body.to_plain_text
    assert_includes body, "Analyse à refaire côté nord"
    assert_includes body, "— Famille Dupont (porteur)"
    assert_includes body, "(résolue)"
  end

  test "annotation dont le document manque → différée puis réparée au rejeu" do
    imp = importer
    imp.run(annotations: [ annotation_row ])
    assert_nil LegacyRef.for("design_annotations", 1)
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "design_annotations").count

    imp.run(**full_args)
    assert LegacyRef.for("design_annotations", 1).present?
  end

  # --- 2. Idempotence : rejeu × 2 = zéro doublon ----------------------------

  test "rejeu × 2 = zéro doublon sur toute la chaîne" do
    create_linked_member!
    create_linked_variety!
    imp = importer
    imp.run(**full_args) # 1er passage : crée tout

    assert_no_difference [ -> { Project.count }, -> { Palette.count }, -> { PaletteItem.count },
                           -> { Concept.count }, -> { PlantMarker.count }, -> { Document.count },
                           -> { ScheduleEntry.count }, -> { ProjectMembership.count },
                           -> { Timesheet.count }, -> { Comment.count }, -> { Recording.count },
                           -> { Tool.count }, -> { LegacyRef.count } ] do
      report = imp.run(**full_args)
      created = report.except(:document_orphans, :unknown_methodology_nodes).values.sum { |r| r[:created] }
      assert_equal 0, created
    end
  end

  test "le rejeu marque tout inchangé, aucun enrichissement spurious" do
    create_linked_member!
    create_linked_variety!
    imp = importer
    imp.run(**full_args)
    report = imp.run(**full_args)
    assert_equal 0, report.except(:document_orphans, :unknown_methodology_nodes).values.sum { |r| r[:enriched] }
    %i[projects palettes palette_items plans markers documents meetings team_members timesheets annotations].each do |k|
      assert_equal 1, report[k][:unchanged], k
    end
  end

  # --- 3. FK non résolue → différé (loggé) + healing au rejeu ---------------

  test "enfants d'un projet absent → différés et loggés, aucun LegacyRef posé" do
    create_linked_member!
    imp = importer
    assert_no_difference [ -> { Palette.count }, -> { Document.count },
                           -> { ScheduleEntry.count }, -> { ProjectMembership.count }, -> { Timesheet.count } ] do
      imp.run(palettes: [ palette_row(project_id: 999) ], documents: [ document_row(project_id: 999) ],
              meetings: [ meeting_row(project_id: 999) ], team_members: [ team_member_row(project_id: 999) ],
              timesheets: [ timesheet_row(project_id: 999) ])
    end
    assert_equal 5, LegacyUnresolvedRef.where(target_table: "design_projects", target_legacy_id: "999").count
    assert_nil LegacyRef.for("design_project_palettes", 1) # aucun LegacyRef posé → rejouable
  end

  test "healing : le projet arrive, le rejeu résout les enfants différés" do
    imp = importer
    imp.run(palettes: [ palette_row ], plans: [ plan_row ]) # projet absent → différés
    assert_nil LegacyRef.for("design_project_palettes", 1)

    imp.run(projects: [ project_row ], palettes: [ palette_row ], plans: [ plan_row ])
    assert_not_nil LegacyRef.for("design_project_palettes", 1)&.new_record
    assert_not_nil LegacyRef.for("design_planting_plans", 1)&.new_record
  end

  test "item dont la palette manque → différé puis réparé au rejeu" do
    imp = importer
    assert_no_difference -> { PaletteItem.count } do
      imp.run(projects: [ project_row ], palette_items: [ item_row ]) # palette absente
    end
    assert LegacyUnresolvedRef.exists?(from_table: "design_project_palette_items", fk_column: "palette_id")

    imp.run(palettes: [ palette_row ], palette_items: [ item_row ])
    assert_not_nil LegacyRef.for("design_project_palette_items", 1)&.new_record
  end

  test "variété Planto absente → item créé sans lien, loggé, réparé au rejeu (healing)" do
    report = importer.run(projects: [ project_row ], palettes: [ palette_row ], palette_items: [ item_row ]).fetch(:palette_items)
    item = LegacyRef.for("design_project_palette_items", 1).new_record
    assert_nil item.external_variety_id # non bloquant : l'item (nom, strate, prix) est préservé
    assert_equal 1, report[:unresolved]
    assert LegacyUnresolvedRef.exists?(from_table: "design_project_palette_items", fk_column: "variety_id")

    variety = create_linked_variety!
    importer.run(palette_items: [ item_row ]) # la variété est là → enrich remplit le champ vide
    assert_equal variety.id.to_s, item.reload.external_variety_id
  end

  test "marqueur dont l'item manque → créé sans lien puis réparé au rejeu" do
    imp = importer
    imp.run(projects: [ project_row ], plans: [ plan_row ], markers: [ marker_row ]) # item absent
    marker = LegacyRef.for("design_plant_markers", 1).new_record
    assert_nil marker.palette_item_id
    assert LegacyUnresolvedRef.exists?(from_table: "design_plant_markers", fk_column: "palette_item_id")

    imp.run(palettes: [ palette_row ], palette_items: [ item_row ], markers: [ marker_row ])
    assert_equal LegacyRef.for("design_project_palette_items", 1).new_record.id, marker.reload.palette_item_id
  end

  # --- 4. Équipe : Member→User, multi-rôles, membre sans accès --------------

  test "deux rôles du même membre → UNE adhésion, deux LegacyRef" do
    create_linked_member!
    importer.run(projects: [ project_row ],
                 team_members: [ team_member_row(id: 1, role: "designer"),
                                 team_member_row(id: 2, role: "project-manager") ])
    assert_equal 1, ProjectMembership.where(project: project_for(1)).where.not(user: User.nova).count
    assert_equal LegacyRef.for("design_team_members", 1).new_record,
                 LegacyRef.for("design_team_members", 2).new_record
  end

  test "membre sans User → adhésion différée (loggée), réparée après promotion" do
    member = create_linked_member!(with_user: false)
    imp = importer
    imp.run(projects: [ project_row ]) # crée le bucket d'abord (+ membership Nova auto)
    assert_no_difference -> { ProjectMembership.count } do
      imp.run(team_members: [ team_member_row ])
    end
    assert LegacyUnresolvedRef.exists?(from_table: "design_team_members", fk_column: "member_id")

    member.promote_to_user!(password: "mot-de-passe-costaud")
    imp.run(team_members: [ team_member_row ])
    assert_equal member.reload.user, LegacyRef.for("design_team_members", 1).new_record.user
  end

  # --- 5. Timesheets : slugs Notion → Member par nom ------------------------

  test "slug Notion résolu par nom : complet, ordre inversé, préfixe unique" do
    Member.create!(name: "Eric Renaux", email: "eric@example.org", locale: "fr").promote_to_user!(password: "mot-de-passe-costaud")
    Member.create!(name: "Teresa Bellini", email: "teresa@example.org", locale: "fr").promote_to_user!(password: "mot-de-passe-costaud")
    Member.create!(name: "Anne Lemercier", email: "anne@example.org", locale: "fr").promote_to_user!(password: "mot-de-passe-costaud")

    importer.run(projects: [ project_row ], timesheets: [
      timesheet_row(id: 1, member_id: "eric-renaux"),
      timesheet_row(id: 2, member_id: "bellini-teresa"), # nom inversé
      timesheet_row(id: 3, member_id: "anne-l")           # préfixe unique
    ])

    assert_equal "Eric Renaux", LegacyRef.for("design_project_timesheets", 1).new_record.user.full_name
    assert_equal "Teresa Bellini", LegacyRef.for("design_project_timesheets", 2).new_record.user.full_name
    assert_equal "Anne Lemercier", LegacyRef.for("design_project_timesheets", 3).new_record.user.full_name
  end

  # Arbitrage Michael 2026-07-07 : membre irrésolu → la timesheet s'importe QUAND
  # MÊME (attribuée au créateur, identifiant legacy tracé en tête de description) ;
  # le rejeu avec surcharge GUÉRIT : ré-attribution + marqueur retiré.
  test "slug ambigu (deux Michael) → import en fallback tracé ; la surcharge guérit au rejeu" do
    brasseur = Member.create!(name: "Michael Brasseur", email: "mh@example.org", locale: "fr")
    brasseur.promote_to_user!(password: "mot-de-passe-costaud")
    Member.create!(name: "Michaël Collignon", email: "md@example.org", locale: "fr").promote_to_user!(password: "mot-de-passe-costaud")
    LegacyRef.link!("members", 26, brasseur)

    imp = importer
    assert_difference -> { Timesheet.count }, 1 do
      imp.run(projects: [ project_row ], timesheets: [ timesheet_row(member_id: "michael") ])
    end
    ts = LegacyRef.for("design_project_timesheets", 1).new_record
    assert_equal imp.creator, ts.user # fallback créateur
    assert_match(/\A\[Membre legacy non rattaché : michael\]/, ts.description)
    assert_includes ts.recording.title, "michael"
    assert_equal 1, LegacyUnresolvedRef.where(from_table: "design_project_timesheets", fk_column: "member_id").count

    # CONCEPTIO_MEMBER_MAP=michael:26 → guérison au rejeu : ré-attribué, marqueur
    # retiré, ET la ref non résolue purgée du ledger (le sweep, aveugle à la map,
    # ne saurait jamais la résoudre — run prod v3).
    assert_no_difference -> { Timesheet.count } do
      importer(member_overrides: { "michael" => "26" }).run(timesheets: [ timesheet_row(member_id: "michael") ])
    end
    ts.reload
    assert_equal brasseur.user, ts.user
    assert_no_match(/Membre legacy non rattaché/, ts.description.to_s)
    assert_includes ts.recording.reload.title, "Michael Brasseur" # #1063 — registre : nom complet
    assert_equal 0, LegacyUnresolvedRef.where(from_table: "design_project_timesheets", fk_column: "member_id").count
  end

  # 2026-08-20 — un identifiant Notion OPAQUE (UUID) ne peut se résoudre par
  # aucun rapprochement de nom : seul un arbitrage explicite le sauve. La chaîne
  # Conceptio n'avait pas d'étape email du tout — 75 lignes en prod derrière six
  # UUID, définitivement bloquées sans elle.
  test "UUID Notion opaque → arbitré par email via le MEMBER-MAP, et guéri au rejeu" do
    uuid = "9f1e2d3c-dd8e-413e-a34a-1138c8a0b97e"
    weberling = Member.create!(name: "Mohammad Weberling", email: "mohammad@exemple.org", locale: "fr")
    weberling.promote_to_user!(password: "mot-de-passe-costaud")

    imp = importer
    imp.run(projects: [ project_row ], timesheets: [ timesheet_row(member_id: uuid) ])
    ts = LegacyRef.for("design_project_timesheets", 1).new_record
    assert_equal imp.creator, ts.user
    assert_match(/Membre legacy non rattaché : #{Regexp.escape(uuid)}/, ts.description)

    importer(member_email_overrides: { uuid => "mohammad@exemple.org" })
      .run(timesheets: [ timesheet_row(member_id: uuid) ])
    ts.reload
    assert_equal weberling.user, ts.user
    assert_no_match(/Membre legacy non rattaché/, ts.description.to_s)
    assert_equal 0, LegacyUnresolvedRef.where(from_table: "design_project_timesheets", fk_column: "member_id").count
  end

  # L'état prod v3 : ligne guérie par un code SANS purge — la ref traîne en
  # mensonge. Le rejeu suivant la purge, même sans marqueur à retirer.
  test "une ligne déjà guérie dont la ref traîne est purgée au rejeu suivant" do
    brasseur = Member.create!(name: "Michael Brasseur", email: "mh@example.org", locale: "fr")
    brasseur.promote_to_user!(password: "mot-de-passe-costaud")
    LegacyRef.link!("members", 26, brasseur)

    importer(member_overrides: { "michael" => "26" }).run(projects: [ project_row ], timesheets: [ timesheet_row(member_id: "michael") ])
    ts = LegacyRef.for("design_project_timesheets", 1).new_record
    assert_equal brasseur.user, ts.user # résolue dès la création — aucun marqueur

    LegacyUnresolvedRef.log!(from_table: "design_project_timesheets", from_legacy_id: "1",
                             fk_column: "member_id", target_table: "members", target_legacy_id: "michael")
    importer(member_overrides: { "michael" => "26" }).run(timesheets: [ timesheet_row(member_id: "michael") ])
    assert_equal 0, LegacyUnresolvedRef.where(from_table: "design_project_timesheets", fk_column: "member_id").count
    assert_equal brasseur.user, ts.reload.user
  end

  test "mode semos → heures non facturables (billable false)" do
    create_linked_member!
    importer.run(projects: [ project_row ], timesheets: [ timesheet_row(mode: "semos") ])
    assert_not LegacyRef.for("design_project_timesheets", 1).new_record.billable
  end

  # --- 6. Documents : orphelins comptés, jamais importés --------------------

  test "document sans project_id (artefact Notion) → compté orphelin, ni importé ni loggé" do
    imp = importer
    assert_no_difference [ -> { Document.count }, -> { LegacyUnresolvedRef.count } ] do
      imp.run(projects: [ project_row ], documents: [ document_row(id: 7, project_id: nil) ])
    end
    assert_equal 1, imp.document_importer.orphans
    assert_nil LegacyRef.for("design_project_documents", 7)
    assert_equal 1, imp.summary[:document_orphans]
  end

  # --- 7. Rapport agrégé -----------------------------------------------------

  test "le récap agrège un Report par table + les orphelins documents" do
    create_linked_member!
    create_linked_variety!
    report = importer.run(**full_args)

    assert_equal %i[projects palettes palette_items plans markers documents meetings
                    team_members timesheets annotations document_orphans
                    site_analyses methodology_items analysis_sections interviews
                    observation_notes soil_samples quotes quote_lines
                    project_clients client_contributions
                    plant_records interventions follow_up_visits
                    unknown_methodology_nodes].sort, report.keys.sort
    %i[projects palettes palette_items plans markers documents meetings team_members timesheets annotations].each do |k|
      assert_equal 1, report[k][:created], k
    end
    assert_equal "design_projects", report[:projects][:table]
    assert_equal "design_project_timesheets", report[:timesheets][:table]
    assert_equal 0, report[:document_orphans]
  end
end
