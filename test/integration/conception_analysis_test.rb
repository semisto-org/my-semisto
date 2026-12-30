require "test_helper"

# 7b.4-V1.x T1 (ISC-512→516) — « l'amont » : l'analyse de site, la trame
# méthodologique, l'entrevue, les notes de terrain et les échantillons de sol.
# Ce que ce banc prouve, et qui ne se voit pas à l'œil : l'écriture PARTIELLE de
# l'analyse (saisir « Sol » n'efface pas « Climat »), l'unicité par projet posée
# sur la SPINE (donc opposable à l'API polymorphe), et l'idempotence du geste de
# cochage.
#
# Epic #1014, Phase 2 (ISC-846) — le banc s'appelait `conceptio_upstream_test` :
# l'amont vivait dans la LENTILLE, sous `/conceptio/designs/:id/analysis`. Il
# vit désormais sous l'outil « Conception » du projet
# (`/projects/:project_id/analysis`), dans le shell Projecto. Le décor perd donc
# le grant `conceptio` À DESSEIN : ce banc ne doit plus rien lui devoir, et un
# grant laissé là masquerait une garde qui redemanderait la lentille.
class ConceptionAnalysisTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.where(user: @user, hub: @hub, interface: "conceptio").destroy_all
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Martin", kind: "design", creator: @user, access: "all_access")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── ISC-512 — l'analyse de site ────────────────────────────────────────────
  test "la page d'analyse crée l'analyse au besoin et rend les 12 sections" do
    assert_difference -> { SiteAnalysis.count }, 1 do
      get project_analysis_path(@design)
    end
    assert_response :success

    SiteAnalysisSections.keys.each do |key|
      assert_select "[data-testid=analysis-section-#{key}]"
    end
    # La section ouverte par défaut rend ses champs, tooltips compris.
    assert_select "[data-testid=analysis-field-climate-temperature]"
    assert_select "[data-testid=analysis-completion]", text: /0%/

    # Rouvrir ne recrée jamais un second exemplaire.
    assert_no_difference -> { SiteAnalysis.count } do
      get project_analysis_path(@design)
    end
  end

  test "un champ s'enregistre seul sans écraser les autres sections" do
    get project_analysis_path(@design)
    analysis = @design.recordings.active.where(recordable_type: "SiteAnalysis").first.recordable

    patch project_site_analysis_path(@design),
          params: { section: "climate", field: "rain", value: "800 mm/an, max en décembre" },
          as: :json
    assert_response :success

    patch project_site_analysis_path(@design),
          params: { section: "soil", field: "texture", value: "limon sableux" },
          as: :json
    assert_response :success

    analysis.reload
    assert_equal "800 mm/an, max en décembre", analysis.field("climate", "rain")
    assert_equal "limon sableux", analysis.field("soil", "texture"),
      "écrire dans une section ne doit jamais effacer une autre"
    assert_equal 2, analysis.filled_fields
    assert_equal 4, analysis.completion_percent # 2 / 55 champs, arrondi
  end

  test "l'autosave rend AUSSI le compteur de la section touchée" do
    # Le rail de gauche est le seul endroit qui dise au designer où il en est dans
    # la section qu'il remplit. Il restait figé à « 0/5 » pendant que le
    # pourcentage global montait : la réponse ne portait que le total. Le libellé
    # arrive rédigé du serveur — le pluriel et la mise en forme ne sont jamais une
    # affaire de JavaScript.
    get project_analysis_path(@design)

    patch project_site_analysis_path(@design),
          params: { section: "climate", field: "rain", value: "800 mm/an" }, as: :json
    assert_response :success
    assert_equal "climate", response.parsed_body["section"]
    assert_equal "1/5", response.parsed_body["section_count_label"]
    assert response.parsed_body["section_filled"], "la section n'est plus vide : la teinte doit suivre"

    patch project_site_analysis_path(@design),
          params: { section: "climate", field: "wind", value: "dominants sud-ouest" }, as: :json
    assert_equal "2/5", response.parsed_body["section_count_label"]

    # Le rail rendu porte le repère que l'autosave vise.
    get project_analysis_path(@design)
    assert_select "[data-testid=analysis-section-count-climate]", text: "2/5"
  end

  test "le zonage coche des catégories et l'accès à l'eau est un booléen" do
    get project_analysis_path(@design)

    patch project_site_analysis_path(@design),
          params: { section: "zoning", field: "categories", value: [ "", "zone_agricole", "zone_naturelle" ] }, as: :json
    patch project_site_analysis_path(@design), params: { water_access: "1" }, as: :json

    analysis = SiteAnalysis.last
    assert_equal %w[zone_agricole zone_naturelle], analysis.zoning_categories
    assert analysis.water_access, "la case « accès à l'eau » doit s'enregistrer"
  end

  test "un champ inconnu est refusé sans exploser" do
    get project_analysis_path(@design)
    analysis = SiteAnalysis.last

    assert_nil analysis.write_field("climate", "prix_du_the", "42")
    assert_nil analysis.write_field("astrologie", "signe", "balance")
    assert_equal 0, analysis.reload.filled_fields
  end

  # ── ISC-513 — la trame méthodologique ──────────────────────────────────────
  test "cocher un point de la trame le compte, et re-cocher le décoche" do
    node = "observation/releve/analyse-de-sol"

    assert_difference -> { MethodologyItem.count }, 1 do
      post project_methodology_items_path(@design), params: { node_key: node }
    end
    assert_equal "done", MethodologyItem.last.status

    # Deuxième clic : bascule, JAMAIS un doublon (la spine refuserait de toute façon).
    assert_no_difference -> { MethodologyItem.count } do
      post project_methodology_items_path(@design), params: { node_key: node }
    end
    assert_equal "todo", MethodologyItem.last.status

    post project_methodology_items_path(@design), params: { node_key: node }
    get project_analysis_path(@design, tab: "methodology", step: "observation")
    assert_response :success
    assert_select "[data-testid='methodology-step-observation']", text: /1\/10/
    assert_select "[data-testid=methodology-progress]", text: "1 point sur 72"
  end

  test "un node_key hors trame est refusé" do
    post project_methodology_items_path(@design), params: { node_key: "observation/inventé" }
    assert_response :not_found
    assert_equal 0, MethodologyItem.count
  end

  test "la note d'un point de méthodologie s'enregistre" do
    post project_methodology_items_path(@design), params: { node_key: "observation/entrevue/questionnaire" }
    recording = @design.recordings.active.where(recordable_type: "MethodologyItem").first

    patch project_methodology_item_path(@design, recording), params: { notes: "Envoyé le 3 mars" }, as: :json
    assert_response :no_content
    assert_equal "Envoyé le 3 mars", recording.recordable.reload.notes
  end

  # ── ISC-514 — l'entrevue ───────────────────────────────────────────────────
  test "l'entrevue se remplit question par question" do
    assert_difference -> { Interview.count }, 1 do
      get project_analysis_path(@design, tab: "interview")
    end
    assert_select "[data-testid=interview-question-motivations]"

    patch project_interview_path(@design),
          params: { question: "motivations", value: "Nourrir la famille" }, as: :json
    assert_response :success
    assert_equal 1, response.parsed_body["answered_count"]
    assert_equal "1 réponse sur 12", response.parsed_body["answered_label"],
      "le pluriel se rédige côté serveur — le JS ne recompose jamais une phrase"

    patch project_interview_path(@design), params: { notes: "Entretien du 12 mars, 2 h" }, as: :json
    interview = Interview.last
    assert_equal "Nourrir la famille", interview.answer("motivations")
    assert_equal "Entretien du 12 mars, 2 h", interview.notes
    # Une question hors trame ne crée rien.
    assert_nil interview.write_answer("couleur_préférée", "vert")
  end

  # ── ISC-515 — les notes de terrain ─────────────────────────────────────────
  test "une note géolocalisée se pose, s'affiche et part à la corbeille" do
    assert_difference -> { ObservationNote.count }, 1 do
      post project_observation_notes_path(@design),
           params: { body: "La haie du fond retient le vent d'ouest", latitude: "50.3281", longitude: "4.8801" }
    end
    note = ObservationNote.last
    assert note.located?

    get project_analysis_path(@design, tab: "observations")
    assert_select "[data-testid=observation-list] li", 1
    assert_select "[data-testid=observation-empty]", 0

    recording = @design.recordings.active.where(recordable_type: "ObservationNote").first
    delete project_observation_note_path(@design, recording)
    assert_equal "trashed", recording.reload.status
  end

  test "une note sans GPS reste valide, une demi-coordonnée est refusée" do
    post project_observation_notes_path(@design), params: { body: "Sol tassé près du portail" }
    assert_equal 1, ObservationNote.count
    assert_not ObservationNote.last.located?

    post project_observation_notes_path(@design), params: { body: "Latitude orpheline", latitude: "50.3" }
    assert_equal 1, ObservationNote.count, "une coordonnée seule ne veut rien dire"
  end

  # ── ISC-516 — les échantillons de sol ──────────────────────────────────────
  test "un échantillon se prélève, le drapeau polluant se voit, les résultats s'écrivent" do
    assert_difference -> { SoilSample.count }, 1 do
      post project_soil_samples_path(@design),
           params: { location_label: "Haut de la prairie", depth_cm: "30", lab_status: "received", pollutant_flag: "1" }
    end
    recording = @design.recordings.active.where(recordable_type: "SoilSample").first
    sample = recording.recordable
    assert sample.pollutant_flag?

    get project_analysis_path(@design, tab: "soil")
    assert_select "[data-testid=soil-pollutant-#{recording.id}]"
    assert_select "[data-testid=result-#{recording.id}-ph]", 0 # champ id, pas testid — le formulaire existe
    assert_select "form input[name=result_key]"

    patch project_soil_sample_path(@design, recording), params: { result_key: "ph", value: "6,4" }, as: :json
    assert_response :no_content
    assert_equal "6,4", sample.reload.result("ph")

    patch project_soil_sample_path(@design, recording), params: { result_key: "prix_du_the", value: "42" }, as: :json
    assert_response :not_found
  end

  test "une profondeur aberrante est refusée" do
    post project_soil_samples_path(@design), params: { location_label: "Trou noir", depth_cm: "9000" }
    assert_equal 0, SoilSample.count
  end

  # ── Les gardes de spine (opposables à l'API polymorphe) ────────────────────
  test "un projet n'a qu'une analyse et qu'une entrevue actives" do
    get project_analysis_path(@design)
    get project_analysis_path(@design, tab: "interview")

    duplicate = Recording.new(bucket: @design, creator: @user, recordable: SiteAnalysis.new, title: "Doublon")
    assert_not duplicate.valid?, "la spine doit refuser une seconde analyse de site"

    interview_duplicate = Recording.new(bucket: @design, creator: @user, recordable: Interview.new, title: "Doublon")
    assert_not interview_duplicate.valid?

    # La corbeille rouvre le droit : on peut refaire une analyse après suppression.
    @design.recordings.active.where(recordable_type: "SiteAnalysis").first.trash!
    resumption = Recording.new(bucket: @design, creator: @user, recordable: SiteAnalysis.new, title: "Reprise")
    assert resumption.valid?, "une analyse en corbeille ne doit pas bloquer la suivante"
  end

  test "un nœud de méthodologie n'est suivi qu'une fois par projet" do
    post project_methodology_items_path(@design), params: { node_key: "observation/releve/notes" }

    duplicate = Recording.new(bucket: @design, creator: @user, title: "Doublon",
                            recordable: MethodologyItem.new(node_key: "observation/releve/notes"))
    assert_not duplicate.valid?

    other = Recording.new(bucket: @design, creator: @user, title: "Autre nœud",
                          recordable: MethodologyItem.new(node_key: "observation/releve/photos-videos"))
    assert other.valid?
  end

  test "l'amont d'un design n'est pas accessible depuis un autre hub" do
    other_hub = hubs(:catalunya)
    other_user = users(:two)
    Membership.find_or_create_by!(user: other_user, hub: other_hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: other_user, hub: other_hub, interface: "conceptio")

    sign_in_as other_user
    post switch_hub_path(other_hub)
    get project_analysis_path(@design)
    assert_response :not_found
  end

  # ── La trame elle-même : un contrat, pas une suggestion ────────────────────
  test "la trame méthodologique est celle du legacy, aux mêmes clés" do
    assert_equal 6, DesignMethodology.tree.size
    assert_equal 106, DesignMethodology.flat_node_keys.size
    assert_equal 72, DesignMethodology.countable_node_keys.size
    assert DesignMethodology.valid_node_key?("design/selection-palette/diversification")
    assert_equal "Analyse de sol (! polluants)", DesignMethodology.label_for("observation/releve/analyse-de-sol")
    assert_equal "Observation", DesignMethodology.label_for("observation")
  end

  test "la trame d'analyse de site couvre les champs du legacy" do
    # Les 11 sections du legacy (SECTION_CORE_FIELDS) + les observations du porteur.
    assert_equal 12, SiteAnalysisSections.keys.size
    assert_equal %w[temperature rain wind sun exposure_constraints], SiteAnalysisSections.fields_for("climate")
    assert_equal %w[texture structure ph organic_matter contamination], SiteAnalysisSections.fields_for("soil")
    assert_equal %w[views identity materials ambience references], SiteAnalysisSections.fields_for("aesthetics")
    assert SiteAnalysisSections.checkbox_options("zoning", "categories").include?("zone_forestiere")
    assert SiteAnalysisSections.tooltip?("climate", "rain")
  end
end
