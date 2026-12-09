require "test_helper"

# ISC-592 — sur un document long, « Modifier » (consultation) est déjà épinglé
# dans la barre permanente ; « Enregistrer » (édition), lui, vivait tout en bas
# du formulaire et disparaissait au premier défilement. Le bouton monte dans la
# barre permanente, HORS du <form> — c'est l'attribut `form` qui les relie.
class StickyEditSaveTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  # « Modifier » vit désormais dans l'app React (qui épingle son propre
  # Enregistrer) : l'adresse v1 y mène, sans former de page Hotwire.
  test "l'édition d'un document mène à l'écran React" do
    vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    document = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                                  recordable: Document.new, title: "Charte")

    get edit_document_path(document)
    assert_redirected_to "/app/projets/#{@project.id}/documents/document/#{document.id}/modifier"
  end

  test "l'édition d'un message mène à l'écran React" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(board), params: { message: { title: "Récolte", body: "<div>x</div>" } }
    message = Recording.where(recordable_type: "Message").order(:created_at).last

    get edit_message_path(message)
    assert_redirected_to "/app/projets/#{@project.id}/messages/#{message.id}/modifier"
  end

  # Le bouton épinglé n'est pas une décoration : il soumet bien le formulaire —
  # côté navigateur via l'attribut `form`, côté serveur par le même PATCH.
  test "le PATCH que porte le bouton épinglé enregistre la correction" do
    vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    document = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                                  recordable: Document.new, title: "Charte")

    patch document_path(document), params: { document: { title: "Charte du cercle", body: "<div>v2</div>" } }
    assert_redirected_to document_path(document)
    assert_equal "Charte du cercle", document.reload.title
  end
end
