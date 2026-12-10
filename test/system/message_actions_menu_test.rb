require "application_system_test_case"

# Message Board (#12/1133) — les actions de gestion (archiver/déplacer/copier/
# corbeille) sont regroupées derrière ••• ; l'engagement reste inline. Capture.
class MessageActionsMenuTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @project = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Belle récolte")
  end

  test "the message ••• groups the manage actions" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "[data-testid=boost-bar]"          # engagement inline
    assert_selector "[data-testid=overflow-trigger]"   # ••• présent
    # Ouvrir le ••• (vrai clic — le bouton est petit dans la barre).
    page.execute_script("document.querySelector('[data-testid=\"overflow-trigger\"]').click()")
    assert_selector "[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR
    within first("[data-testid=overflow-panel]:not([hidden])") do
      assert_selector "[data-testid=spine-archive]"
    end
    screenshot_responsive("message-actions-menu")
  end
end
