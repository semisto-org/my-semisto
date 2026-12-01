require "application_system_test_case"

# Phase 6b.2a — surfaces de gestion des référentiels Academio (hub-scopés) : un
# membre GRANTÉ liste, crée et supprime les lieux de formation et les types
# d'activité du hub. Layout « interface », libellés FR. Captures desktop + mobile
# (lieux + types) pour la PR.
class AcademioReferentielsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
  end

  test "gérer les lieux de formation du hub" do
    sign_in_as @user

    visit academio_locations_path
    # 2026-10-28 — Réglages est un onglet, ses référentiels des onglets secondaires.
    assert_selector "[data-testid=academio-tab-settings][aria-current=page]"
    assert_selector "[data-testid=academio-subtab-locations][aria-current=page]"

    # Formulaire replié derrière son bouton d'en-tête (#696). On CLIQUE le vrai
    # bouton : l'ancien banc ouvrait le panneau par script (« le clic se perd en
    # headless ») et masquait ainsi un bouton mort sur les quatre référentiels
    # (retour Michael 2026-10-07, cf. academio_bouton_ajout_test).
    find("[data-testid=new-location]").click
    find("[data-testid=new-location-name]", visible: :all).set("Ferme des 4 Sources")
    fill_in "training_location[address]", with: "Rue du Bois 1, Yvoir"
    find("[data-testid=create-location]", visible: :all).click

    assert_text "Ferme des 4 Sources"
    assert_selector "[data-testid=location-row]", minimum: 1
    assert @hub.training_locations.exists?(name: "Ferme des 4 Sources")
    screenshot_responsive("academio-lieux")
  end

  test "gérer les types d'activité du hub" do
    sign_in_as @user

    visit academio_types_path
    # 2026-10-28 — « Types d'activité » est un onglet secondaire d'Activités.
    assert_selector "[data-testid=academio-tab-activities][aria-current=page]"
    assert_selector "[data-testid=academio-subtab-types][aria-current=page]"

    # « Ajouter un type d'activité » ouvre le formulaire COMPLET, sur sa page.
    find("[data-testid=new-type]").click
    assert_current_path new_academio_type_path
    find("[data-testid=type-name]").set("Stage d'initiation")
    find("[data-testid=save-type]").click

    assert_text "Stage d'initiation"
    assert @hub.training_types.exists?(name: "Stage d'initiation")
    visit academio_types_path
    assert_selector "[data-testid=type-row]", minimum: 1
    screenshot_responsive("academio-types")
  end
end
