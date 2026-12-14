require "test_helper"

# ISC-79 — Formatting text (Basecamp article 1091): rich formatting in the
# composers (bold, italic, headings, lists, quotes, code, links). Depuis le
# mandat 2026-08-17 (« All new text editor », ISC-600), le composer de message
# est l'éditeur partagé Lexxy, plus Trix.
class FormattingWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # Session Academy : le composeur et la page d'un message d'un projet ordinaire sont ceux de l'app
    # React (#293) ; la v1 reste servie ici, et c'est elle que ce test mesure.
    @project = Project.create!(hub: @hub, name: "Session", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  test "the message composer is the shared Lexxy rich-text editor" do
    get new_message_board_message_path(@board)
    assert_response :success
    # L'élément PORTE le nom du champ (custom element associé au formulaire) —
    # il n'y a plus d'input caché rendu côté serveur, c'est Lexxy qui soumet.
    assert_select "lexxy-editor[name=?][toolbar=?]", "message[body]", "message_body_toolbar"
    assert_select "lexxy-toolbar#message_body_toolbar"
  end

  test "rich formatting persists and renders" do
    post message_board_messages_path(@board), params: {
      message: { title: "Format", category: "Annonce",
                 body: "<div>Texte <strong>gras</strong> et <em>italique</em></div><ul><li>point</li></ul>" }
    }
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    get message_path(message)
    assert_response :success
    assert_select "strong", text: "gras"
    assert_select "em", text: "italique"
    assert_select "ul li", text: "point"
  end
end
