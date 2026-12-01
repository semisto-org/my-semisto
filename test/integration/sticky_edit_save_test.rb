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

  test "l'édition d'un document épingle Enregistrer et Annuler dans la barre permanente" do
    vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    document = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                                  recordable: Document.new, title: "Charte")

    get edit_document_path(document)
    assert_response :success

    # La barre est bien la COLLANTE du layout — pas une bande maison qui défile.
    bar = css_select("[data-testid=perma-toolbar]").first
    assert bar.present?, "l'écran d'édition n'avait aucune barre permanente"
    assert_includes bar["class"], "sticky"

    # Le bouton vit dans la barre, hors du formulaire, relié par l'attribut `form`.
    assert_select "[data-testid=perma-toolbar] [data-testid=document-edit-save][form=document-edit-form]"
    assert_select "form#document-edit-form"
    assert_select "form#document-edit-form input[type=submit]", 0,
                  "le submit ne doit plus vivre en bas du formulaire"

    # Annuler ramène à la consultation sans enregistrer.
    assert_select "[data-testid=perma-toolbar] a[data-testid=document-edit-cancel][href=?]",
                  document_path(document)
  end

  test "l'édition d'un message épingle Enregistrer et Annuler dans la barre permanente" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(board), params: { message: { title: "Récolte", body: "<div>x</div>" } }
    message = Recording.where(recordable_type: "Message").order(:created_at).last

    get edit_message_path(message)
    assert_response :success

    assert_select "[data-testid=perma-toolbar] [data-testid=message-edit-save][form=message-edit-form]"
    assert_select "form#message-edit-form"
    assert_select "form#message-edit-form input[type=submit]", 0,
                  "le submit ne doit plus vivre en bas du formulaire"
    assert_select "[data-testid=perma-toolbar] a[data-testid=message-edit-cancel][href=?]",
                  message_path(message)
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
