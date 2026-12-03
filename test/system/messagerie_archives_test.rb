require "application_system_test_case"

# Les canaux des projets ARCHIVÉS, AU NAVIGATEUR (Michael, 2026-10-07) : ce que
# l'intégration ne peut pas prouver — que la ligne cachée apparaît quand on
# tape dans « Aller à », disparaît quand on vide le champ, et que le canal
# ouvert dit, au téléphone comme au bureau, qu'il faut désarchiver le projet.
class MessagerieArchivesSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    vivant = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    vivant.project_memberships.find_or_create_by!(user: @user)
    (vivant.tools.find_by(kind: "campfire") || vivant.install_tool!(kind: "campfire", name: "Chat", creator: @user))

    @projet = Project.create!(hub: @hub, name: "Verger d'Erpent", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
    @salon.recordable.lines.create!(creator: @user, body: "Les 40 fruitiers sont en terre, on se revoit au printemps.")
    @projet.archive!
  end

  test "« Aller à » retrouve le canal archivé, qui s'ouvre en lecture seule" do
    sign_in_as @user
    visit messagerie_path(liste: 1)
    assert_selector "[data-testid=messagerie-canal]", text: "Verger Dupont"
    assert_no_selector "[data-testid=messagerie-canal-archive]"
    assert_no_selector "[data-testid=messagerie-titre-archives]"

    find("[data-testid=messagerie-recherche]").set("verger")
    assert_selector "[data-testid=messagerie-titre-archives]", text: "Projets archivés"
    assert_selector "[data-testid=messagerie-canal-archive]", text: "Verger d'Erpent"
    screenshot_responsive("messagerie-aller-a-archives")

    find("[data-testid=messagerie-recherche]").set("")
    assert_no_selector "[data-testid=messagerie-canal-archive]"

    find("[data-testid=messagerie-recherche]").set("erpent")
    find("[data-testid=messagerie-canal-archive]", text: "Verger d'Erpent").click
    assert_selector "[data-testid=canal-archive]", text: "désarchive le projet", wait: ATTENTE_SERVEUR
    assert_text "Les 40 fruitiers sont en terre"
    assert_no_selector "form#composer"
    screenshot_responsive("messagerie-canal-archive")

    click_on "Désarchiver le projet"
    assert_selector "form#composer", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=canal-archive]"
    assert_equal "active", @projet.reload.status
  end
end
