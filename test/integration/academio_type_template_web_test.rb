require "test_helper"

# Phase 6b (parité Academy, inc. 1), le type d'activité est un GABARIT : catégories/packs
# par défaut, formateurs. Les gabarits de checklist et de tâches et la galerie ont été retirés
# le 2026-10-28 (les workflows les remplacent). Grant-gated academio, hub-scopé. L'écran
# d'édition est la fiche React (`api_my_academy_types_test` lit et écrit les mêmes champs) ;
# ici, l'écriture v1 (PATCH) qui reste servie.
class AcademioTypeTemplateWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @type = @hub.training_types.create!(name: "Stage d'initiation")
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

  test "notes du type : enregistrées en texte riche" do
    patch academio_type_path(@type), params: { training_type: {
      notes: "<p>Prévoir des <strong>bottes</strong> si pluie.</p>"
    } }
    assert_response :redirect
    assert_includes @type.reload.notes.body.to_html, "<strong>bottes</strong>"
  end

  # La page de gabarit mène à la fiche React ; le type d'un autre hub reste un 404 (jamais une redirection).
  test "isolation hub : on n'édite pas le type d'un autre hub" do
    other = hubs(:catalunya).training_types.create!(name: "Autre")
    get edit_academio_type_path(other)
    assert_response :not_found # show_exceptions :rescuable → 404 (pas de raise)
  end
end
