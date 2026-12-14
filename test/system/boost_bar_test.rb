require "application_system_test_case"

# Barre de boost partagée (#12, art. 1099) — chips avatar + ✕ retrait + Booster,
# généralisée (message, carte, réponses de check-in). Capture desktop + mobile.
class BoostBarTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @project = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Belle récolte")
    @message.boosts.create!(booster: @user, content: "🙌")
    @message.boosts.create!(booster: @user, content: "🌱")
  end

  test "the shared boost bar shows avatar chips and a Booster button" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "[data-testid=boost-bar]"
    assert_selector "[data-testid=boost-chip]", minimum: 2
    assert_selector "[data-testid=boost-button]"
    screenshot_responsive("boost-bar")
  end
end
