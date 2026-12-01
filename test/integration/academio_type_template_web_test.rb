require "test_helper"

# Phase 6b (parité Academy, inc. 1) — le type d'activité est un GABARIT : écran
# d'édition riche (catégories/packs par défaut, formateurs). Les gabarits de
# checklist et de tâches et la galerie ont été retirés le 2026-10-28 (les
# workflows les remplacent). Grant-gated academio, hub-scopé.
class AcademioTypeTemplateWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @type = @hub.training_types.create!(name: "Stage d'initiation")
  end

  test "la liste des types donne accès à l'éditeur de gabarit" do
    get academio_types_path
    assert_response :success
    assert_select "[data-testid=type-edit-template][href=?]", edit_academio_type_path(@type)
    assert_select "[data-testid=type-template-summary]"
  end

  test "l'éditeur de gabarit rend tous les champs" do
    get edit_academio_type_path(@type)
    assert_response :success
    assert_select "[data-testid=training-type-form]"
    %w[tt-categories tt-packs tt-trainers-field].each do |tid|
      assert_select "[data-testid=#{tid}]", 1
    end
    %w[tt-checklist tt-tasks tt-gallery].each do |tid|
      assert_select "[data-testid=#{tid}]", 0
    end
    assert_select "label", text: "Page web du type d'activité"
  end

  test "enregistre le gabarit complet (catégories, packs, formateurs)" do
    formatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    patch academio_type_path(@type), params: { training_type: {
      name: "Stage d'initiation",
      default_categories: "Adulte | 120 | 30 | 12\nEnfant | 60 | 15 | 8",
      default_packs: "Week-end | 240 | 60",
      trainer_ids: [ formatrice.id ]
    } }
    assert_response :redirect

    @type.reload
    assert_equal 2, @type.default_categories.size
    assert_equal 12000, @type.default_categories.first[:price_cents]
    assert_equal 24000, @type.default_packs.first[:price_cents]
    assert_equal [ formatrice.id ], @type.trainer_ids
  end

  test "notes du type : éditeur riche, enregistrées en texte riche" do
    get edit_academio_type_path(@type)
    assert_select "lexxy-editor[data-testid=type-notes][name=?]", "training_type[notes]"
    assert_select "lexxy-editor[data-testid=type-notes][placeholder]", 0

    patch academio_type_path(@type), params: { training_type: {
      notes: "<p>Prévoir des <strong>bottes</strong> si pluie.</p>"
    } }
    assert_response :redirect
    assert_includes @type.reload.notes.body.to_html, "<strong>bottes</strong>"

    get edit_academio_type_path(@type)
    assert_includes response.body, "bottes"
  end

  test "isolation hub : on n'édite pas le type d'un autre hub" do
    other = hubs(:catalunya).training_types.create!(name: "Autre")
    get edit_academio_type_path(other)
    assert_response :not_found # show_exceptions :rescuable → 404 (pas de raise)
  end
end
