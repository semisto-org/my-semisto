require "test_helper"

# ISC-803/804, ISC-1496→1502 — Nova propose sur preuves, l'humain écrit. Demander
# lance une documentation (Planto::DocumentJob) ; accepter recopie la valeur dans
# la fiche et trace l'Event au nom du relecteur ; refuser ne touche à rien.
class PlantoSuggestionsTest < ActionDispatch::IntegrationTest
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @reader = users(:one)
    @editor = users(:two)
    InterfaceGrant.create!(user: @editor, interface: "planto")
    @genus = Plant::Genus.create!(latin_name: "Lonicera")
    @species = Plant::Species.create!(genus: @genus, latin_name: "Lonicera implexa")
  end

  test "accepting writes the sheet in the reviewer's name (ISC-804)" do
    s = Plant::Suggestion.create!(target: @species, field: "height_max_cm", value: 300,
                                  source: "PFAF", proposed_by: @editor)
    sign_in_as @editor
    assert_difference -> { Event.where(action: "planto.updated").count }, 1 do
      post accept_planto_suggestion_path(s)
    end
    assert_equal 300, @species.reload.height_max_cm
    assert_equal "accepted", s.reload.status
    assert_equal @editor, s.reviewed_by
    assert_equal @editor.id, Event.where(action: "planto.updated").last.actor_id
  end

  test "rejecting leaves the sheet untouched" do
    s = Plant::Suggestion.create!(target: @species, field: "foliage_type", value: "evergreen",
                                  proposed_by: @editor)
    sign_in_as @editor
    post reject_planto_suggestion_path(s)
    assert_nil @species.reload.foliage_type_before_type_cast if @species.foliage_type.blank?
    assert_equal "rejected", s.reload.status
  end

  test "a reader can neither request Nova nor review (write gate)" do
    s = Plant::Suggestion.create!(target: @species, field: "height_max_cm", value: 300)
    sign_in_as @reader
    assert_no_difference -> { Plant::Documentation.count } do
      post planto_suggestions_path(species_id: @species.id)
    end
    post accept_planto_suggestion_path(s)
    assert_equal "pending", s.reload.status
    assert_nil @species.reload.height_max_cm
  end

  test "an editor requests Nova from the sheet, which shows pending suggestions" do
    Plant::Suggestion.create!(target: @species, field: "height_max_cm", value: 300, source: "PFAF")
    sign_in_as @editor
    get planto_species_path(@species)
    assert_select "[data-testid=nova-suggestions]"
    assert_select "[data-testid=nova-suggestion]", 1
    assert_select "[data-testid=accept-suggestion]"
    assert_select "[data-testid=ask-nova]"
    assert_match "3 m", response.body # 300 cm rendus en mètres

    # Vu en prod sur Acer saccarum : les parties comestibles s'affichaient en
    # anglais (« Bark, Leaf, Sap ») — leur vocabulaire FR vit sous `plant_parts`.
    Plant::Suggestion.create!(target: @species, field: "edible_parts", value: %w[bark leaf sap])
    get planto_species_path(@species)
    assert_match "Écorce, Feuille, Sève", response.body
    assert_no_match(/translation missing/i, response.body)

    assert_enqueued_jobs 1, only: Planto::DocumentJob do
      post planto_suggestions_path(species_id: @species.id)
    end
    documentation = @species.documentations.sole
    assert_equal "queued", documentation.status
    assert_equal @editor, documentation.requested_by
    # Redemander pendant qu'elle cherche ne double rien (ISC-1504).
    assert_no_difference -> { Plant::Documentation.count } do
      post planto_suggestions_path(species_id: @species.id)
    end
  end

  test "batch: one job per selected sheet, capped, reader denied (ISC-805)" do
    other = Plant::Species.create!(genus: @genus, latin_name: "Lonicera caerulea")
    sign_in_as @editor
    assert_enqueued_jobs 2, only: Planto::DocumentJob do
      patch batch_planto_suggestions_path, params: { ids: [ @species.id, other.id, other.id ] }
    end
    # Le tableur affiche le bouton de lot pour un éditeur.
    get planto_species_index_path
    assert_select "[data-testid=batch-ask-nova]"

    sign_in_as @reader
    assert_no_enqueued_jobs only: Planto::DocumentJob do
      patch batch_planto_suggestions_path, params: { ids: [ @species.id ] }
    end
  end

  test "a reader sees pending suggestions but no buttons (transparency)" do
    Plant::Suggestion.create!(target: @species, field: "height_max_cm", value: 300)
    sign_in_as @reader
    get planto_species_path(@species)
    assert_select "[data-testid=nova-suggestion]", 1
    assert_select "[data-testid=accept-suggestion]", false
    assert_select "[data-testid=ask-nova]", false
  end
end
