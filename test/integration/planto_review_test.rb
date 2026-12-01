require "test_helper"

# ISC-1496→1502 — la fiche suit Nova en direct ; les lots partent de l'accueil ;
# l'espace « À valider » rassemble les propositions et accepte d'un geste ce
# que les sources disaient nettement.
class PlantoReviewTest < ActionDispatch::IntegrationTest
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @reader = users(:one)
    @editor = users(:two)
    InterfaceGrant.create!(user: @editor, interface: "planto")
    @genus = Plant::Genus.create!(latin_name: "Prunus")
    @mahaleb = Plant::Species.create!(genus: @genus, latin_name: "Prunus mahaleb")
    @spinosa = Plant::Species.create!(genus: @genus, latin_name: "Prunus spinosa")
  end

  def suggest(species, field, value, confidence:, kind: "fill", previous: nil)
    Plant::Suggestion.create!(target: species, field: field, value: value, confidence: confidence, kind: kind,
                              previous_value: previous, source: "PFAF", source_url: "https://pfaf.org/x",
                              excerpt: "Prunus mahaleb is a deciduous Tree growing to 9 m.", proposed_by: User.nova)
  end

  test "ISC-1496 — the sheet shows the live documentation: sources, findings, then evidence-backed proposals" do
    Plant::Documentation.create!(species: @mahaleb, status: "running", sources: [
      { "key" => "pfaf", "name" => "PFAF", "status" => "done", "url" => "https://pfaf.org/x", "found" => { "plant_type" => "tree", "height_max_cm" => 900 } },
      { "key" => "wikipedia", "name" => "Wikipédia (EN)", "status" => "judging" }
    ])
    sign_in_as @editor
    get planto_species_path(@mahaleb)
    assert_select "turbo-cable-stream-source" # la page suit le flux de la fiche
    assert_select "meta[name=turbo-refresh-method][content=morph]"
    assert_select "[data-testid=nova-running]"
    assert_select "[data-testid=ask-nova]", false
    assert_select "[data-testid=nova-source][data-status=done]", 1
    assert_select "[data-testid=nova-source][data-status=judging]", 1
    assert_select "[data-testid=nova-source-found]", text: /Arbre · ↕ 9 m/

    Plant::Documentation.where(species: @mahaleb).update_all(status: "done", finished_at: Time.current)
    suggest(@mahaleb, "plant_type", "tree", confidence: 0.98)
    get planto_species_path(@mahaleb)
    assert_select "[data-testid=nova-suggestion]", 1
    assert_select "[data-testid=suggestion-evidence] blockquote", text: /deciduous Tree/
    assert_select "[data-testid=suggestion-source][href='https://pfaf.org/x']", text: "PFAF"
    assert_select "[data-testid=suggestion-confidence]", text: /98 %/
    assert_select "[data-testid=ask-nova]"
  end

  test "a contested proposal shows what the other source said" do
    s = suggest(@mahaleb, "soil_moisture", "moist", confidence: 0.5)
    s.update!(alternatives: [ { "source" => "Wikipédia (EN)", "value" => "dry", "confidence" => 0.96 } ])
    sign_in_as @editor
    get planto_species_path(@mahaleb)
    assert_select "[data-testid=suggestion-dissent]", text: /Wikipédia \(EN\) dit plutôt : Sec/
  end

  test "ISC-1503 — a failed documentation says why on the sheet" do
    Plant::Documentation.create!(species: @mahaleb, status: "failed", finished_at: Time.current,
                                 error: I18n.t("planto.documentation.errors.missing_key"))
    sign_in_as @editor
    get planto_species_path(@mahaleb)
    assert_select "[data-testid=nova-failed]", text: /TYPESAFE_API_KEY/
  end

  test "ISC-1495 — a correction shows the value it would replace" do
    suggest(@mahaleb, "plant_type", "small-shrub", confidence: 0.97, kind: "correction", previous: "tree")
    sign_in_as @editor
    get planto_species_path(@mahaleb)
    assert_select "[data-testid=suggestion-correction]"
    assert_select "[data-testid=suggestion-previous]", text: "Arbre"
    assert_select "[data-testid=accept-suggestion]", value: I18n.t("planto.suggestions.accept_correction")
  end

  test "ISC-1497 — a silent criterion launches a batch on its silent sheets" do
    @mahaleb.update!(height_max_cm: 900)
    sign_in_as @editor
    get planto_root_path
    assert_select "[data-testid=nova-criterion-height]"
    assert_enqueued_jobs 1, only: Planto::DocumentJob do
      post planto_documentation_batches_path(scope_kind: "criterion", field: "height")
    end
    batch = Plant::DocumentationBatch.sole
    assert_equal "criterion", batch.scope_kind
    assert_equal 1, batch.total
    assert_equal [ @spinosa ], batch.documentations.map(&:species)
    assert_redirected_to planto_suggestions_path
    follow_redirect!
    assert_select "[data-testid=review-batch]", 1
    assert_select "[data-testid=review-batch-progress]", text: "0 / 1 fiches"
  end

  test "ISC-1498/1499 — a genus batch skips sheets in flight or documented recently" do
    Plant::Documentation.create!(species: @mahaleb, status: "done", finished_at: 2.days.ago)
    sign_in_as @editor
    get planto_root_path
    assert_select "[data-testid=nova-genus-#{@genus.id}]"
    post planto_documentation_batches_path(scope_kind: "genus", genus_id: @genus.id)
    assert_equal [ @spinosa ], Plant::DocumentationBatch.sole.documentations.map(&:species)

    # Tout le genre est en vol ou récent : aucun lot vide n'est créé.
    assert_no_difference -> { Plant::DocumentationBatch.count } do
      post planto_documentation_batches_path(scope_kind: "genus", genus_id: @genus.id)
    end
    assert_redirected_to planto_root_path
  end

  test "ISC-1502 — a reader launches nothing and sees no batch buttons" do
    sign_in_as @reader
    get planto_root_path
    assert_select "[data-testid^=nova-criterion-]", false
    assert_select "[data-testid^=nova-genus-]", false
    assert_no_difference -> { Plant::DocumentationBatch.count } do
      post planto_documentation_batches_path(scope_kind: "genus", genus_id: @genus.id)
    end
  end

  test "ISC-1500 — the review space groups proposals by sheet, filters by kind and criterion" do
    suggest(@mahaleb, "plant_type", "tree", confidence: 0.98)
    suggest(@mahaleb, "foliage_type", "deciduous", confidence: 0.7)
    suggest(@spinosa, "plant_type", "small-shrub", confidence: 0.95, kind: "correction", previous: "tree")
    sign_in_as @reader
    get planto_suggestions_path
    assert_response :success
    assert_select "[data-testid=tab-review] [data-testid=review-count]", text: "3"
    assert_select "[data-testid=review-group]", 2
    assert_select "[data-testid=nova-suggestion]", 3
    # Un lecteur voit tout, ne tranche rien.
    assert_select "[data-testid=accept-suggestion]", false
    assert_select "[data-testid=accept-confident]", false

    get planto_suggestions_path(kind: "correction")
    assert_select "[data-testid=nova-suggestion]", 1
    assert_select "[data-testid=nova-suggestion][data-kind=correction]"

    get planto_suggestions_path(field: "foliage_type")
    assert_select "[data-testid=nova-suggestion]", 1
    assert_select "[data-testid=nova-suggestion][data-field=foliage_type]"
  end

  test "ISC-1500 — an empty review space says where to start" do
    sign_in_as @editor
    get planto_suggestions_path
    assert_select "[data-testid=review-empty]"
  end

  test "ISC-1501 — accept everything ≥ 90 % in the current filter, each in the reviewer's name" do
    confident = suggest(@mahaleb, "plant_type", "tree", confidence: 0.98)
    unsure = suggest(@mahaleb, "foliage_type", "deciduous", confidence: 0.7)
    other_field = suggest(@spinosa, "height_max_cm", 400, confidence: 0.99)
    sign_in_as @editor
    get planto_suggestions_path(field: "plant_type")
    assert_select "[data-testid=accept-confident]"

    assert_difference -> { Event.where(action: "planto.updated", actor: @editor).count }, 1 do
      post accept_confident_planto_suggestions_path(field: "plant_type")
    end
    assert_redirected_to planto_suggestions_path(field: "plant_type")
    assert_equal "accepted", confident.reload.status
    assert_equal "tree", @mahaleb.reload.plant_type
    assert_equal "pending", unsure.reload.status
    assert_equal "pending", other_field.reload.status

    post accept_confident_planto_suggestions_path
    assert_equal "accepted", other_field.reload.status
    assert_equal 400, @spinosa.reload.height_max_cm
    assert_equal "pending", unsure.reload.status
  end

  test "ISC-1502 — a reader cannot accept in bulk" do
    s = suggest(@mahaleb, "plant_type", "tree", confidence: 0.98)
    sign_in_as @reader
    post accept_confident_planto_suggestions_path
    assert_equal "pending", s.reload.status
  end

  test "accepting from the review space comes back to it" do
    s = suggest(@mahaleb, "plant_type", "tree", confidence: 0.98)
    sign_in_as @editor
    post accept_planto_suggestion_path(s), headers: { "HTTP_REFERER" => planto_suggestions_url }
    assert_redirected_to planto_suggestions_url
  end
end
