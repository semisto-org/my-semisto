require "application_system_test_case"

# Chat (#12, ISC-183) — réactions d'une ligne de chat : les pastilles dans la
# bulle, la grille d'emoji en tête du menu ···. Capture.
class ChatBoostTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @chat = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    line = @chat.recordable.lines.create!(creator: @user, body: "On a une belle récolte de pommes cette année 🍎")
    line.boost!(booster: @user, content: "🙌")
  end

  test "a chat line shows boost chips and the emoji grid in its ··· menu" do
    sign_in_as @user
    visit messagerie_salon_path(@chat)
    assert_selector "[data-testid=campfire-line]"
    assert_selector "[data-testid=chat-boost-chip]"
    # #596 — c'était `[data-testid=chat-boost-button]`, le 🙌 de survol de la
    # bulle. Le geste d'ajout vit désormais dans le menu ···, replié tant que le
    # `<details>` est fermé : d'où `visible: :all`, comme pour l'ancien bouton
    # qui n'apparaissait qu'au survol.
    assert_selector "[data-testid=chat-boost-menu-emoji]", count: Boost::QUICK_MENU.size, visible: :all
    screenshot_responsive("chat-boost")
  end
end
