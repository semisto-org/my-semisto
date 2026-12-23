require "test_helper"

# Les liens vers ce qui vit hors projet (seau `Library` : messages, tâches et dossiers du collectif).
# Suivre la notification d'un commentaire sur un message du collectif répondait 500 : la page v1
# demandait son type de projet à la Bibliothèque. Toutes les portes mènent désormais à l'écran React.
class CollectiveLinksTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other = users(:two)
    @library = Library.ensure_for!(@hub, creator: @me)
    sign_in_as @me
    post switch_hub_path(@hub)
    @elements = Current.set(user: @me, hub: @hub) { compose_elements }
  end

  def compose(parent, recordable, title)
    Recording.compose!(bucket: @library, creator: @me, parent: parent, recordable: recordable, title: title)
  end

  def compose_elements
    board = @library.ensure_message_board!(@me)
    todoset = @library.ensure_todoset!(@me)
    root = @library.root_recording
    message = compose(board, Message.new, "Demande à traiter")
    list = compose(todoset, Todolist.new, "Accueil")
    todo = compose(list, Todo.new, "Répondre")
    folder = compose(root, Vault.new, "Archives")
    document = compose(folder, Document.new, "Notes")
    link = compose(folder, CloudLink.new(url: "https://exemple.org"), "Lien")
    {
      board => "/app/messages",
      message => "/app/messages/#{message.id}",
      compose(message, Comment.new(body: "Vu"), "Vu") => "/app/messages/#{message.id}",
      todoset => "/app/tasks",
      list => "/app/tasks/todolists/#{list.id}",
      todo => "/app/tasks/todos/#{todo.id}",
      compose(todo, Comment.new(body: "Fait"), "Fait") => "/app/tasks/todos/#{todo.id}",
      root => "/app/bibliotheque",
      folder => "/app/bibliotheque/dossiers/#{folder.id}",
      document => "/app/bibliotheque/documents/#{document.id}",
      link => "/app/bibliotheque/liens/#{link.id}",
      compose(document, Comment.new(body: "Relu"), "Relu") => "/app/bibliotheque/documents/#{document.id}"
    }
  end

  def expected(recording, path)
    recording.recordable_type == "Comment" ? "#{path}#comment-#{recording.id}" : path
  end

  test "a notification opens the React screen of every out-of-project element" do
    @elements.each do |recording, path|
      notification = Notification.create!(recipient: @me, actor: @other, recording: recording, hub: @hub, kind: "comment")
      get "/ouvrir/notification/#{notification.id}"
      assert_redirected_to expected(recording, path), recording.recordable_type
      assert notification.reload.read_at

      get open_notification_path(notification)
      assert_redirected_to expected(recording, path), recording.recordable_type
    end
  end

  test "the old address of an out-of-project element redirects to its React screen" do
    @elements.each do |recording, path|
      helper = EverythingHelper::DEEP_LINKED_TYPES[recording.recordable_type]
      next unless helper

      get public_send(helper, recording)
      assert_redirected_to path, recording.recordable_type
    end
  end

  test "editing an out-of-project message from its old address opens the React editor" do
    message = @elements.keys.find { _1.recordable_type == "Message" }
    get edit_message_path(message)
    assert_redirected_to "/app/messages/#{message.id}/edit"
  end

  test "editing a document or a link of the library from its old address opens its viewer" do
    %w[Document CloudLink].each do |type|
      recording, path = @elements.find { |r, _| r.recordable_type == type }
      get public_send("edit_#{type.underscore}_path", recording)
      assert_redirected_to path
    end
  end

  test "a file of the library opens on its viewer, and every path exists in the app" do
    upload = Recording.new(id: 5, bucket: @library, recordable_type: "Upload", parent: @library.root_recording)
    assert_equal "/bibliotheque/fichiers/5", LienV2.app_path(upload)
    source = File.read(Rails.root.join("frontend/src/app/App.tsx"))
    %w[messages messages/:messageId messages/:messageId/edit bibliotheque bibliotheque/dossiers/:dossierId
       bibliotheque/documents/:id bibliotheque/fichiers/:id bibliotheque/liens/:id].each do |route|
      assert_includes source, %(path: "#{route}")
    end
  end

  test "a restricted message stays closed to those who cannot read it" do
    message = @elements.keys.find { _1.recordable_type == "Message" }
    MessageGroupGrant.create!(recording: message, group: Group.create!(hub: @hub, name: "Bureau"))
    sign_in_as @other
    post switch_hub_path(@hub)
    get "/ouvrir/recording/#{message.id}"
    assert_response :not_found
    get message_path(message)
    assert_response :not_found
  end
end
