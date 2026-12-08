require "application_system_test_case"

# #789 — un brouillon donné à relire : le lien s'engendre à la demande depuis la
# liste, et la page servie est en lecture seule. Source des captures de la PR.
class DraftShareLinkTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @draft = Draft.create!(hub: @hub, user: @user, kind: "message", message_board_recording: @board,
                           title: "Rotation des cultures 2027",
                           body: "<div>Trois parcelles, un cycle de quatre ans. Reste à trancher la place du sarrasin.</div>")
  end

  test "demander le lien depuis la liste, puis relire le brouillon" do
    sign_in_as @user
    visit drafts_path(ancienne: 1)

    assert_selector "[data-testid=draft-share]"
    assert_no_selector "[data-testid=draft-copy-link]"
    js_click "[data-testid=draft-share]"

    # Le lien existe maintenant : « Copier le lien » remplace « Partager ».
    assert_selector "[data-testid=draft-copy-link]"
    assert_no_selector "[data-testid=draft-share]"
    screenshot_fullpage("789-drafts-index-copy-link")

    # La relecture se lit en React : l'ancienne adresse y renvoie.
    visit shared_draft_path(@draft.reload.share_token)
    assert_current_path %r{\A/app/brouillons/partage/#{Regexp.escape(@draft.share_token)}}, url: false
  end
end
