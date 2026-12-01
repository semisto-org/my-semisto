require "application_system_test_case"

# #1447 — mettre un canal en sourdine, au navigateur : le bouton de l'en-tête
# bascule, et la colonne grise le canal, sans pastille. Desktop + mobile.
class ChannelMuteSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @ami = User.create!(email_address: "ami-sourdine@terranova.test", password: "password-ami-1234", full_name: "Ami Dupont")
    Membership.create!(user: @ami, hub: @hub, role: "member")
    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    @projet.project_memberships.find_or_create_by!(user: @ami)
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
  end

  test "le bouton de l'en-tête met le canal en sourdine et la colonne le grise" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    find("[data-testid=messagerie-sourdine][data-sourdine=false]", wait: ATTENTE_SERVEUR).click

    assert_selector "[data-testid=messagerie-sourdine][data-sourdine=true]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=messagerie-canal][data-sourdine=true] [data-testid=messagerie-sourdine-icone]"
    assert ChannelMute.muted?(@user, @salon.recordable)

    # Du bavardage arrive : ni gras ni pastille sur un canal en sourdine.
    visit messagerie_path(liste: 1)
    @salon.recordable.lines.create!(creator: @ami, body: "Il pleut")
    visit messagerie_path(liste: 1)
    assert_selector "[data-testid=messagerie-canal][data-sourdine=true]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=messagerie-canal][data-sourdine=true] [data-testid=messagerie-non-lus]"
    assert_no_selector "[data-testid=messagerie-non-lus-section]"
    assert_no_selector "[data-testid=my-bar-pings-badge]", visible: :all
    screenshot_responsive("messagerie-sourdine")
  end
end
