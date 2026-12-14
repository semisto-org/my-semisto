require "test_helper"

# #31 — Mise en page imprimable (print stylesheet, Basecamp art. 1135).
# Sanity serveur uniquement : les pages de contenu (message / document / to-dos)
# se rendent et portent les marqueurs print attendus — le chrome du shell est
# masqué à l'impression (`print:hidden`) et le conteneur de contenu existe
# (`data-print-content`). Le RENDU d'impression réel (média print, export PDF)
# est vérifié par Michael via Playwright `page.emulateMedia({ media: "print" })`.
class PrintWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "the shell chrome carries print:hidden on internal pages" do
    get root_path(ancienne: 1)
    assert_response :success
    # Header (bouton Accueil / jump menu) et footer (My Bar) retirés à l'impression.
    assert_select "header.print\\:hidden", { minimum: 1 }, "le header doit porter print:hidden"
    assert_select "footer.print\\:hidden", { minimum: 1 }, "le footer (My Bar) doit porter print:hidden"
  end

  test "a message renders with print markers and a print-hidden action bar" do
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    session = session_academy!(hub: @hub, user: @user)
    board   = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: session, creator: @user, parent: board,
                                 recordable: Message.new, title: "Lancement du projet")
    message.recordable.update!(body: "On démarre la conception du jardin-forêt.")

    get message_path(message)
    assert_response :success
    assert_match "Lancement du projet", response.body            # contenu présent
    # Conteneur de contenu imprimable explicite.
    assert_select "article[data-print-content]", { minimum: 1 }
    # La barre d'actions (boost/suivre/déplacer/corbeille) est masquée à l'impression.
    assert_select ".print\\:hidden", { minimum: 1 }, "des éléments print:hidden doivent exister"
    assert_match "print-hide", response.body                     # alias sémantique posé
  end

  test "a document renders with a print-content container" do
    # Session Academy : la page v1 d'un document d'un projet ordinaire est celle de l'app React (#294), dont
    # l'impression (fil d'Ariane, gestes et composeur de commentaire masqués) est dans `Document.test.tsx`.
    session = session_academy!(hub: @hub, user: @user)
    vault = session.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    doc   = Recording.compose!(bucket: session, creator: @user, parent: vault,
                               recordable: Document.new, title: "Charte du jardin")
    doc.recordable.update!(body: "Les règles de conception.")

    get document_path(doc)
    assert_response :success
    assert_match "Charte du jardin", response.body
    assert_select "article[data-print-content]", { minimum: 1 }
    assert_select ".print\\:hidden", { minimum: 1 }
  end

  test "a todoset renders lists in a print-content container" do
    set  = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set,
                              recordable: Todolist.new, title: "Sprint")
    Recording.compose!(bucket: @project, creator: @user, parent: list,
                       recordable: Todo.new, title: "Planter le sureau")

    get todoset_path(set, ancienne: 1)
    assert_response :success
    assert_match "Planter le sureau", response.body
    # Le bloc des listes est marqué comme contenu imprimable.
    assert_select "[data-print-content]", { minimum: 1 }
    # La case d'état de la tâche reste visible à l'impression (print-keep).
    assert_match "print-keep", response.body
  end
end
