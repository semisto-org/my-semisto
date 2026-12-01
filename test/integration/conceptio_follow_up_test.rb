require "test_helper"

# 7b.4-V1.x T9 (ISC-533/534, §6.10) — le suivi de vie. Ce que ce banc tient :
# l'écart entre le PLAN et le TERRAIN est visible (c'est l'information du
# suivi), et la date de plantation ancre la vue temporelle sur le réel au lieu
# de la laisser tourner dans le vide.
class ConceptioFollowUpTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin suivi", kind: "design", creator: @user, access: "all_access")
    palette = @design.install_tool!(kind: "palette", creator: @user).root_recording
    # Espèce MESURÉE : l'ancrage de la vue temporelle sur la date de plantation
    # (ISC-534) ne s'observe que si l'onglet Temporel est ouvert, et il ne
    # s'ouvre plus sans donnée de croissance (décision 14).
    species = Plant::Species.create!(latin_name: "Malus domestica", common_names_fr: "Pommier",
                                     plant_type: "tree", maturity_years: 12, production_start_year: 5)
    @item = Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Pommier",
                               recordable: PaletteItem.new(name: "Malus domestica", common_name: "Pommier",
                                                           strata: "canopy", quantity: 4, status: "validated",
                                                           plant_species: species)).recordable
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "l'écran s'ouvre et dit l'écart entre le plan et le terrain" do
    get project_follow_up_path(@design)
    assert_response :success
    assert_select "[data-testid=register-empty]"
    assert_select "[data-testid=not-planted]"
    assert_select "[data-testid=register-ratio]", text: /0 inscrites/
  end

  test "inscrire une plante au registre, la suivre, puis la retirer" do
    assert_difference -> { PlantRecord.count }, 1 do
      post project_follow_up_entries_path(@design),
           params: { entry: "plant", palette_item_id: @item.id, health_score: "90", notes: "Reprise correcte" }
    end
    record = PlantRecord.last
    assert_equal [ "alive", 90, "Pommier" ], [ record.status, record.health_score, record.display_name ]

    recording = @design.recordings.active.where(recordable_type: "PlantRecord").first
    patch project_follow_up_entry_path(@design, recording), params: { status: "struggling", health_score: "40" }, as: :json
    assert_response :success
    assert_equal [ "struggling", 40 ], [ record.reload.status, record.health_score ]

    delete project_follow_up_entry_path(@design, recording)
    assert_equal "trashed", recording.reload.status
  end

  # « Pommier » quatre fois de suite ne désigne personne : le suivi parle d'un
  # individu — celui qui souffre, celui qu'on a remplacé.
  test "le registre inscrit un plant PRÉCIS du plan, et le nomme par son numéro" do
    scene = Recording.compose!(bucket: @design, creator: @user, recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    marqueur = Recording.compose!(bucket: @design, creator: @user, parent: scene, title: "Pommier",
                                  recordable: PlantMarker.new(x: 0.4, y: 0.3, number: 7, palette_item: @item)).recordable

    get project_follow_up_path(@design)
    assert_select "[data-testid=record-plant] optgroup[label='Plants placés sur le plan'] option", text: "Pommier n° 7"

    post project_follow_up_entries_path(@design),
         params: { entry: "plant", plant_ref: "marker:#{marqueur.id}", notes: "Sec de l'été" }
    record = PlantRecord.last
    assert_equal [ marqueur.id, @item.id, "Pommier n° 7" ],
                 [ record.plant_marker_id, record.palette_item_id, record.display_name ]

    # Inscrit, il quitte la liste des plants à inscrire : on ne le suit pas deux fois.
    get project_follow_up_path(@design)
    assert_select "[data-testid=record-plant] option[value='marker:#{marqueur.id}']", 0
    assert_select "[data-testid=record-plant] option[value='item:#{@item.id}']", 1

    # Et sa note se réécrit — un suivi s'écrit dans le temps.
    recording = @design.recordings.active.where(recordable_type: "PlantRecord").first
    assert_select "[data-testid=record-notes-#{recording.id}][value='Sec de l\\'été']"
    patch project_follow_up_entry_path(@design, recording), params: { notes: "Reparti de la souche" }, as: :json
    assert_equal "Reparti de la souche", record.reload.notes
  end

  test "un marqueur d'un autre projet ne s'inscrit pas au registre" do
    autre = Project.create!(hub: @hub, name: "Autre jardin", kind: "design", creator: @user, access: "all_access")
    scene = Recording.compose!(bucket: autre, creator: @user, recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    etranger = Recording.compose!(bucket: autre, creator: @user, parent: scene, title: "Étranger",
                                  recordable: PlantMarker.new(x: 0.2, y: 0.2, number: 3)).recordable

    post project_follow_up_entries_path(@design), params: { entry: "plant", plant_ref: "marker:#{etranger.id}" }
    assert_nil PlantRecord.last&.plant_marker_id
  end

  test "un score de santé aberrant est ramené dans ses bornes plutôt que refusé" do
    post project_follow_up_entries_path(@design), params: { entry: "plant", palette_item_id: @item.id }
    recording = @design.recordings.active.where(recordable_type: "PlantRecord").first

    patch project_follow_up_entry_path(@design, recording), params: { health_score: "500" }, as: :json
    assert_equal 100, recording.recordable.reload.health_score
  end

  test "une intervention et une visite se consignent, datées et typées" do
    assert_difference -> { Intervention.count }, 1 do
      post project_follow_up_entries_path(@design),
           params: { entry: "intervention", happened_on: "2026-04-15", kind: "pruning", notes: "Taille de formation" }
    end
    assert_equal [ Date.new(2026, 4, 15), "pruning" ], [ Intervention.last.happened_on, Intervention.last.kind ]

    assert_difference -> { FollowUpVisit.count }, 1 do
      post project_follow_up_entries_path(@design),
           params: { entry: "visit", happened_on: "2026-06-01", kind: "first_year", notes: "Tout reprend bien" }
    end
    assert_equal "first_year", FollowUpVisit.last.kind

    get project_follow_up_path(@design)
    assert_select "[data-testid^=intervention-]", 1
    assert_select "[data-testid^=visit-]", 1
  end

  test "un type d'intervention inconnu n'écrit rien" do
    assert_no_difference -> { Intervention.count } do
      post project_follow_up_entries_path(@design),
           params: { entry: "intervention", happened_on: "2026-04-15", kind: "sorcellerie" }
    end
  end

  # ── ISC-534 — l'ancrage sur le réel ───────────────────────────────────────
  test "la date de plantation donne son âge au jardin" do
    patch project_follow_up_path(@design), params: { design_planted_on: 3.years.ago.to_date.to_s }
    assert_equal 3.years.ago.to_date, @design.reload.design_planted_on

    get project_follow_up_path(@design)
    assert_select "[data-testid=garden-age]", text: /3 ans/
    assert_select "[data-testid=not-planted]", 0
  end

  test "la vue temporelle s'ancre sur l'année réelle et confronte le registre au plan" do
    concept_recording = @design.install_tool!(kind: "plan", creator: @user).root_recording
    concept_recording.recordable.update!(width_m: 40, height_m: 25)
    patch_recording = Recording.compose!(bucket: @design, creator: @user, parent: concept_recording, title: "Verger",
                                         recordable: Patch.new(name: "Verger", state: "validated",
                                                               vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ], [ 0, 0.5 ] ]))
    Recording.compose!(bucket: @design, creator: @user, parent: patch_recording, title: "Pommier",
                       recordable: PatchItem.new(palette_item_id: @item.id, quantity: 10))

    @design.update!(design_planted_on: 4.years.ago.to_date)
    3.times { post project_follow_up_entries_path(@design), params: { entry: "plant", palette_item_id: @item.id } }
    @design.recordings.active.where(recordable_type: "PlantRecord").first.recordable.update!(status: "dead")

    get project_conception_editor_path(@design, tab: "temporal")
    assert_response :success
    assert_select "[data-testid=temporal-observed]", text: /2 plantes vivantes, 3 au registre pour 10 au plan/

    scene = TemporalScene.new(concept: concept_recording.recordable, patch_recordings: [ patch_recording ],
                              items_by_patch: { patch_recording.id => Recording.active.where(parent_id: patch_recording.id, recordable_type: "PatchItem").preload(recordable: :palette_item).to_a },
                              horizon: 15, planted_on: @design.design_planted_on,
                              plant_records: @design.recordings.active.where(recordable_type: "PlantRecord").map(&:recordable))
    assert_in_delta 4.0, scene.to_payload[:current_year], 0.05
  end

  test "sans date de plantation, la vue temporelle reste une simulation et le dit" do
    concept_recording = @design.install_tool!(kind: "plan", creator: @user).root_recording
    concept_recording.recordable.update!(width_m: 40, height_m: 25)
    scene = TemporalScene.new(concept: concept_recording.recordable, patch_recordings: [], items_by_patch: {}, horizon: 15)

    payload = scene.to_payload
    assert_nil payload[:current_year]
    assert_nil payload[:observed], "sans registre, on n'invente pas d'observation"
  end

  test "le suivi d'un design d'un autre hub reste invisible" do
    autre_user = users(:two)
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: autre_user, hub: autre_hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: autre_user, hub: autre_hub, interface: "conceptio")

    sign_in_as autre_user
    post switch_hub_path(autre_hub)
    get project_follow_up_path(@design)
    assert_response :not_found
  end
end
