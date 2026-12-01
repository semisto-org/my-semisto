require "application_system_test_case"

# Créer un canal depuis la Messagerie (Michael, 2026-10-28) — à l'écran : le
# « + » ouvre la modale, on choisit le projet, on nomme le canal, et le canal
# créé s'ouvre. Captures dans tmp/screenshots/ pour la PR.
class MessagingNewChannelSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @projet = Project.create!(hub: @hub, name: "Jardin-forêt d'Erpent", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    @projet.install_tool!(kind: "campfire", name: "Général", creator: @user)
    sign_in_as @user
  end

  test "le « + » ouvre la modale, et le canal créé s'affiche" do
    # Depuis un canal ouvert : son projet est déjà choisi dans la modale.
    visit messagerie_salon_path(@projet.salons.first.root_recording)
    find("[data-testid='messagerie-nouveau-canal']").click
    assert_selector "dialog[data-testid='new-channel-modal'][open]"

    within "dialog[data-testid='new-channel-modal']" do
      assert_equal @projet.id.to_s, find("[data-testid='new-channel-project-select']", visible: :all).value
      assert_text "Jardin-forêt d'Erpent"
      fill_in "new-channel-name", with: "logistique"
    end
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
    page.save_screenshot(Rails.root.join("tmp/screenshots/nouveau-canal-modale-desktop.png").to_s)

    click_on "Créer le canal"

    assert_selector "a[data-testid='messagerie-canal'][aria-current='page']", text: "logistique"
    salon = @projet.salons.find { |t| t.root_recording.title == "logistique" }
    assert_current_path messagerie_salon_path(salon.root_recording)
    page.save_screenshot(Rails.root.join("tmp/screenshots/nouveau-canal-cree-desktop.png").to_s)
  end

  test "fermer la modale puis la rouvrir la rejoue" do
    visit messagerie_path(liste: 1)
    find("[data-testid='messagerie-nouveau-canal']").click
    within("dialog[data-testid='new-channel-modal']") { find("[data-testid='modal-close']").click }
    assert_no_selector "dialog[data-testid='new-channel-modal'][open]"

    find("[data-testid='messagerie-nouveau-canal']").click
    assert_selector "dialog[data-testid='new-channel-modal'][open]"
  end
end
