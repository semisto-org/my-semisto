require "test_helper"

# Relecture de #268 : la porte v1 des messages et documents de projet trie les
# pièces d'un corps riche comme l'API, et un texte qui porte une pièce que
# l'éditeur de l'app ne sait pas garder (filet horizontal) reste modifiable en v1.
class RichAttachmentsV1Test < ActionDispatch::IntegrationTest
  HAIRLINE = %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>).freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board, recordable: Message.new, title: "Filet")
    @message.recordable.update!(body: "<p>Avant</p>")
    ActionText::RichText.where(record: @message.recordable).update_all(body: HAIRLINE) # corps déjà stocké, hors tri
    @document = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Filet")
    @document.recordable.update!(body: "<p>Avant</p>")
    ActionText::RichText.where(record: @document.recordable).update_all(body: HAIRLINE)
  end

  test "un message au filet horizontal se modifie dans l'app React : l'éditeur garde le filet" do
    assert Message.find(@message.recordable.id).body.body.attachments.any?
    get edit_message_path(@message)
    assert_redirected_to "/app/projects/#{@project.id}/messages/#{@message.id}/edit"
  end

  test "un document au filet horizontal se modifie dans l'app React : l'éditeur garde le filet" do
    assert Document.find(@document.recordable.id).body.body.attachments.any?
    get edit_document_path(@document)
    assert_redirected_to "/app/projects/#{@project.id}/documents/document/#{@document.id}/edit"
  end

  test "sans pièce non-fichier, la modification d'un message ou d'un document reste dans l'app" do
    @message.recordable.update!(body: "<p>Simple</p>")
    get edit_message_path(@message)
    assert_redirected_to "/app/projects/#{@project.id}/messages/#{@message.id}/edit"
    @document.recordable.update!(body: "<p>Simple</p>")
    get edit_document_path(@document)
    assert_redirected_to "/app/projects/#{@project.id}/documents/document/#{@document.id}/edit"
  end

  test "messages#update et documents#update trient aussi les pièces douteuses" do
    doubtful = %(<p>x</p><action-text-attachment url="javascript:alert(1)" content-type="image/png"></action-text-attachment>) +
              %(<figure data-trix-attachment='{"sgid":"bidon"}'></figure><action-text-attachment sgid="faux"></action-text-attachment>)
    patch message_path(@message), params: { message: { body: doubtful } }
    assert_response :redirect
    assert_equal 0, @message.reload.recordable.body.body.attachments.size
    patch document_path(@document), params: { document: { body: doubtful } }
    assert_response :redirect
    assert_equal 0, @document.reload.recordable.body.body.attachments.size
    assert_not_includes @document.recordable.body.to_s, "javascript:"
  end
end
