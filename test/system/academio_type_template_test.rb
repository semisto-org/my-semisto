require "application_system_test_case"

# Phase 6b (parité Academy, inc. 1) — éditeur de GABARIT du type d'activité.
class AcademioTypeTemplateTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    formatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    @type = @hub.training_types.create!(
      name: "Stage d'initiation forêt-jardin", color: "#22C55E",
      description: "Deux jours pour poser les bases d'un jardin-forêt.",
      default_categories: [ { label: "Adulte", price_cents: 12000, deposit_cents: 3000, max_spots: 12 },
                            { label: "Étudiant", price_cents: 8000, deposit_cents: 2000, max_spots: 4 } ],
      default_packs: [ { name: "Week-end complet", price_cents: 24000, deposit_cents: 6000 } ],
      trainer_ids: [ formatrice.id ])
  end

  test "the type template editor renders the full gabarit" do
    sign_in_as @user
    visit edit_academio_type_path(@type)
    assert_selector "[data-testid=training-type-form]"
    assert_selector "[data-testid=tt-categories]"
    assert_field "training_type[default_categories]", with: /Adulte \| 120 \| 30 \| 12/
    screenshot_responsive("academio-type-template")
  end
end
