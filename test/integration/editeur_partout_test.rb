require "test_helper"

# ISC-600 — « All new text editor » (parité basecamp.com/5, mandat 2026-08-17) :
# chez eux, le nouvel éditeur (tables, Markdown, code coloré) n'est pas la
# feature d'un écran, c'est L'ÉDITEUR, partout. Ici : messages, documents,
# commentaires du spine, notes de tâches et check-ins rendent tous
# `shared/_rich_editor` — un Lexxy à barre COMPLÈTE, plus un Trix nu.
#
# Ce que ce fichier épingle, et que les tests par écran n'épinglent pas :
#   - la barre est un FRÈRE posé AVANT l'éditeur (l'ordre de promotion des
#     custom elements sous Turbo — mesuré sur le chat, un éditeur promu avant
#     sa barre la cherche en vain) ;
#   - deux éditeurs sur une même page n'ont JAMAIS la même barre (l'éditeur la
#     retrouve par `getElementById` — deux ids identiques, et le second répond
#     au mauvais) ;
#   - le HTML écrit du temps de Trix se relit tel quel dans Lexxy ;
#   - un tableau — LE marqueur du nouvel éditeur — traverse le sanitizer.
class EditeurPartoutTest < ActionDispatch::IntegrationTest
  BOUTONS = %w[image attach bold italic strike heading highlight link quote code
               bullet-list number-list table divider undo redo more].freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle éditeur", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  # Chaque éditeur de la page retrouve SA barre : l'id qu'il désigne existe,
  # une seule fois, et c'est son frère précédent immédiat.
  def assert_barres_appariees(doc = Nokogiri::HTML5(response.body))
    editeurs = doc.css("lexxy-editor[toolbar]")
    assert editeurs.any?, "aucun éditeur partagé sur la page"
    editeurs.each do |editeur|
      id = editeur["toolbar"]
      assert_equal 1, doc.css("lexxy-toolbar##{id}").size, "la barre ##{id} doit exister une fois exactement"
      frere = editeur.previous_element
      assert_equal [ "lexxy-toolbar", id ], [ frere&.name, frere&.[]("id") ],
        "la barre ##{id} doit être le FRÈRE précédent immédiat de son éditeur"
    end
    editeurs
  end

  test "le composer de message porte la barre complète, en frère posé avant l'éditeur" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    get new_message_board_message_path(board)
    assert_response :success

    assert_barres_appariees
    assert_select "lexxy-toolbar#message_body_toolbar" do
      BOUTONS.each do |bouton|
        assert_select "[data-testid=editor-format-#{bouton}]", 1, "le bouton « #{bouton} » manque à la barre"
      end
    end
    # Aucun Trix ne subsiste sur cet écran.
    assert_select "trix-editor", 0
  end

  test "un message écrit du temps de Trix se relit tel quel à l'édition" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(board), params: {
      message: { title: "Greffage", body: "<div>Porte-greffe <strong>franc</strong></div>" }
    }
    message = Recording.where(recordable_type: "Message").order(:created_at).last

    get edit_message_path(message)
    assert_response :success
    assert_select "lexxy-editor[name=?]", "message[body]"
    assert_select "lexxy-editor[value*=?]", "franc"
  end

  test "le corps d'un document s'édite dans l'éditeur partagé, valeur relue" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    post vault_documents_path(vault), params: { document: { title: "Charte", body: "<div>Nos <em>règles</em></div>" } }
    document = Recording.where(recordable_type: "Document").order(:created_at).last

    get edit_document_path(document)
    assert_response :success
    assert_barres_appariees
    assert_select "lexxy-editor[toolbar=document_body_toolbar][value*=?]", "règles"
  end

  test "le fil de commentaires du spine compose en Lexxy, et un tableau traverse" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(board), params: { message: { title: "Plan", body: "<div>Le plan</div>" } }
    message = Recording.where(recordable_type: "Message").order(:created_at).last

    get message_path(message)
    assert_response :success
    assert_select "[data-testid=comment-form]" do
      assert_select "lexxy-editor[name=?]", "comment[body]"
    end
    assert_barres_appariees

    # Le marqueur du nouvel éditeur : un tableau, posté puis RENDU — le
    # sanitizer du gem le laisse passer, la page l'affiche en table.
    post message_comments_path(message), params: {
      comment: { body: "<table><tbody><tr><td>Semis</td><td>Mars</td></tr></tbody></table>" }
    }
    get message_path(message)
    assert_select "[data-testid=comment] table td", text: "Semis"
  end

  test "les notes d'une tâche : éditeur partagé, HTML Trix existant relu tel quel" do
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    post todoset_todolists_path(set), params: { todolist: { title: "Pépinière" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Bouturer", notes: "<div>Saule <strong>tortueux</strong></div>" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    get todo_path(todo)
    assert_response :success
    assert_barres_appariees
    assert_select "lexxy-editor[data-testid=todo-notes-editor][value*=?]", "tortueux"
    # Le composeur de commentaires du bas de page est le même éditeur.
    assert_select "[data-testid=recording-comments] lexxy-editor[name=?]", "comment[body]"
  end

  test "deux listes sur un todoset = deux formulaires, chaque éditeur a SA barre" do
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    post todoset_todolists_path(set), params: { todolist: { title: "Semis" } }
    post todoset_todolists_path(set), params: { todolist: { title: "Greffes" } }

    get todoset_path(set)
    assert_response :success
    editeurs = assert_barres_appariees
    ids = editeurs.map { |e| e["toolbar"] }
    assert_operator editeurs.size, :>=, 2, "les deux lignes d'ajout doivent porter chacune leur éditeur"
    assert_equal ids.uniq, ids, "deux éditeurs ne peuvent pas désigner la même barre"
  end

  # Le layout « editor » (plein écran Conceptio) ne partage pas la tête
  # d'assets d'application : sans lien explicite, le composeur d'annotation du
  # panneau rendrait un lexxy-editor SANS la feuille mécanique du gem (flex de
  # la barre, placeholder, grille du surligneur) — et aucun test ne le voyait.
  test "le layout plein écran de Conceptio lie la feuille du gem Lexxy" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    design = Project.create!(hub: @hub, name: "Jardin-forêt Lexxy", kind: "design", creator: @user, access: "all_access")

    get project_conception_editor_path(design)
    assert_response :success
    assert_select "head link[rel=stylesheet][href*=?]", "lexxy", 1,
      "la feuille du gem Lexxy doit être liée par le layout « editor »"
  end

  test "une réponse de check-in s'écrit dans l'éditeur partagé" do
    questionnaire = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
    question = Recording.compose!(bucket: @project, creator: @user, parent: questionnaire,
                                  recordable: Question.new(frequency: "weekly"), title: "Sur quoi tu bosses ?")

    get question_path(question)
    assert_response :success
    assert_barres_appariees
    assert_select "lexxy-editor[name=?][toolbar=answer_body_toolbar]", "answer[body]"
  end
end
