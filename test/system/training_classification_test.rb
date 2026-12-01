require "application_system_test_case"

# ISC-837/838 (epic #1013) — un MEMBRE DU PROJET (sans aucun grant) ouvre les
# réglages de la formation, lui assigne un TYPE d'activité + un LIEU (référentiels
# hub-scopés, FK nullable), et voit la persistance + l'affichage. Isolation hub
# prouvée au niveau UI : un type d'un AUTRE hub n'apparaît pas dans le select.
# Shell Projecto, libellés FR. Captures desktop + mobile pour la PR.
class TrainingClassificationTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Aucun grant academio : l'appartenance au projet suffit (ISC-838).
    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @training = @activity.participant_list_root(creator: @user)

    # Référentiels du hub courant (proposés dans les selects).
    @type = @hub.training_types.create!(name: "Stage d'initiation", color: "#22C55E")
    @location = @hub.training_locations.create!(name: "Ferme des 4 Sources", address: "Rue du Bois 1, Yvoir")

    # Référentiel d'un AUTRE hub — ne doit JAMAIS apparaître ici (isolation stricte).
    other_hub = @user.memberships.map(&:hub).find { |h| h != @hub } || hubs(:catalunya)
    @foreign_type = other_hub.training_types.create!(name: "Type interdit", color: "#EF4444")
  end

  test "assigner un type et un lieu à une activité, avec isolation hub" do
    sign_in_as @user

    visit edit_project_training_path(@activity)
    assert_selector "[data-testid=activity-classification]"
    assert_selector "[data-testid=activity-type]", text: I18n.t("academio.classification.no_type")
    assert_selector "[data-testid=activity-location]", text: I18n.t("academio.classification.no_location")

    # Isolation hub au niveau UI : le type d'un autre hub n'est pas proposé.
    within "[data-testid=activity-type-select]" do
      assert_no_selector "option", text: "Type interdit"
      assert_selector "option", text: "Stage d'initiation"
    end

    select "Stage d'initiation", from: "project[training_type_id]"
    select "Ferme des 4 Sources", from: "project[training_location_id]"
    click_on I18n.t("academio.classification.save")

    # Persistance prouvée + affichage.
    assert_text I18n.t("flash.academio_activities.updated")
    assert_selector "[data-testid=activity-type]", text: "Stage d'initiation"
    assert_selector "[data-testid=activity-location]", text: "Ferme des 4 Sources"
    assert_equal @type, @activity.reload.training_type
    assert_equal @location, @activity.reload.training_location
    screenshot_responsive("formation-reglages-type-lieu")

    # La liste des activités (la LENTILLE, elle, reste grant-gated) montre aussi le
    # type (couleur) + le lieu.
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    # Refonte, étape 6 — une session rangée au catalogue s'affiche sur la page de
    # son activité.
    visit academio_activity_path(@type)
    within "[data-testid=activity-row]", match: :first do
      assert_selector "[data-testid=activity-row-type]", text: "Stage d'initiation"
      assert_selector "[data-testid=activity-row-location]", text: "Ferme des 4 Sources"
    end
    screenshot_responsive("academio-activites-liste-type-lieu")
  end

  test "détacher le type et le lieu (option Aucun)" do
    @activity.update!(training_type: @type, training_location: @location)
    sign_in_as @user

    visit edit_project_training_path(@activity)
    select I18n.t("academio.classification.none"), from: "project[training_type_id]"
    select I18n.t("academio.classification.none"), from: "project[training_location_id]"
    click_on I18n.t("academio.classification.save")

    assert_selector "[data-testid=activity-type]", text: I18n.t("academio.classification.no_type")
    assert_nil @activity.reload.training_type
    assert_nil @activity.reload.training_location
  end
end
