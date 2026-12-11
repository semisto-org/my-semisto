require "application_system_test_case"

# #788 — les brouillons : « Continuer la rédaction… » en tête de l'outil, et
# l'écran d'édition qui rejoue destination, catégorie et mode de notification.
# Sert aussi de source aux captures jointes à la PR.
class DraftsContinueWritingTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @category = MessageCategory.create!(bucket: @project, emoji: "💡", name: "Proposition")
    @draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                           message_category: @category, notify_mode: "none", title: "Rotation des cultures 2027",
                           body: "<div>Trois parcelles, un cycle de quatre ans. Reste à trancher la place du sarrasin.</div>")
  end

  test "le tableau annonce le brouillon en cours, et le lien mène au composeur" do
    sign_in_as @user
    visit message_board_path(@board, ancienne: 1)

    assert_selector "[data-testid=continue-writing]"
    assert_text "Rotation des cultures 2027"
    screenshot_fullpage("788-message-board-continue-writing")

    js_click "[data-testid=continue-writing-link]"
    # La destination est RAPPELÉE, pas redemandée — c'est tout l'objet de l'issue.
    assert_selector "[data-testid=draft-destination]"
    assert_text "Annonces"
    assert_selector "[data-testid=draft-category-select]"
    assert_selector "[data-testid=draft-publish]"
    screenshot_fullpage("788-draft-edit")
  end
end
