require "application_system_test_case"

# ── #1204 — TROIS ÉCRANS D'OUTIL, VUS PAR UN LECTEUR NON MEMBRE ──────────────
#
# Le banc d'intégration (`read_only_write_actions_test`) balaye TOUS les
# écrans d'outil et interdit la FORME d'un geste d'écriture dans le DOM rendu.
# Celui-ci fait l'autre moitié du travail, celle qu'un rendu serveur ne peut pas
# faire : il ouvre les écrans dans un vrai navigateur, avec le JavaScript branché
# — les menus `<details>`, les tiroirs Stimulus et les zones de dépôt n'existent
# qu'à ce moment-là, et c'est là qu'un geste masqué côté serveur pourrait
# reparaître côté client.
#
# Trois outils, choisis parce qu'ils couvrent trois mécaniques différentes :
# Messages (un bouton « Nouveau… » nu), To-dos (des cases à cocher et un grip par
# ligne), Docs & Files (un menu déplié et une zone de dépôt). Et le bookmark, qui
# doit RESTER sur chacun.
class ReadOnlyToolScreensTest < ApplicationSystemTestCase
  setup do
    @owner = users(:one)
    @reader = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @owner, hub: @hub) { |m| m.role = "admin" }
    Membership.find_or_create_by!(user: @reader, hub: @hub) { |m| m.role = "member" }

    # #1042 — LE MEMBRE DU BANC EST UN UTILISATEUR NEUF, adhérent d'UN SEUL hub.
    # `users(:one)` appartient aux deux hubs des fixtures et l'ordre de ses
    # adhésions dépend d'identifiants hachés : `sign_in_as` pouvait le déposer en
    # Catalogne pendant que le décor vivait en Wallonie, et l'écran d'outil
    # répondait alors 404 — un rouge qui accuse la vue pour une raison de hub.
    # Mesuré une fois sur ce banc ; corrigé à la racine plutôt que réessayé.
    @member = User.create!(email_address: "membre-1204@example.com", password: "password",
                           full_name: "Margot Membre")
    Membership.create!(user: @member, hub: @hub, role: "member")

    Current.user = @owner
    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "circle",
                              creator: @owner, access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @owner)
    @project.project_memberships.find_or_create_by!(user: @member)

    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @owner).root_recording
    Recording.compose!(bucket: @project, creator: @owner, parent: @board,
                       recordable: Message.new(body: "Le programme se cale cette semaine."),
                       title: "Réunion du 9 septembre")

    @todoset = @project.install_tool!(kind: "todoset", creator: @owner).root_recording
    list = Recording.compose!(bucket: @project, creator: @owner, parent: @todoset,
                               recordable: Todolist.new, title: "Préparer le cursus")
    Recording.compose!(bucket: @project, creator: @owner, parent: list,
                       recordable: Todo.new, title: "Écrire le programme")

    @vault = @project.install_tool!(kind: "vault", creator: @owner).root_recording
    Recording.compose!(bucket: @project, creator: @owner, parent: @vault,
                       recordable: Document.new, title: "Charte du verger")
  ensure
    Current.user = nil
  end

  test "un lecteur non membre parcourt trois écrans d'outil sans un seul geste d'écriture" do
    sign_in_as @reader

    # ── 1. MESSAGES ────────────────────────────────────────────────────────────
    visit message_board_path(@board, ancienne: 1)
    assert_text "Réunion du 9 septembre", wait: SERVER_WAIT
    assert_no_selector "a[href$='/messages/new']"
    # « Modifier les catégories… » : un écran de gestion dont l'URL ne dit rien.
    assert_no_selector "[data-testid=mb-edit-categories]"
    assert_selector "[data-testid=pt-bookmark]"
    assert_selector "[data-testid=pt-lecture-seule]"

    # ── 2. TO-DOS ──────────────────────────────────────────────────────────────
    visit todoset_path(@todoset, ancienne: 1)
    assert_text "Préparer le cursus", wait: SERVER_WAIT
    assert_text "Écrire le programme"
    assert_no_selector "[data-testid=todoset-new-list]"
    assert_no_selector "[data-testid=todo-add-trigger]"
    assert_no_selector "[data-testid=loose-todo-add]"
    # La case est DESSINÉE (l'état se lit) mais ce n'est plus un bouton.
    assert_selector "[data-testid=todo-box-lecture]"
    assert_no_selector "[data-testid=todo-select-box]"
    assert_selector "[data-testid=pt-bookmark]"

    # ── 3. DOCS & FILES ────────────────────────────────────────────────────────
    visit vault_path(@vault, ancienne: 1)
    assert_text "Charte du verger", wait: SERVER_WAIT
    assert_no_selector "[data-testid=vault-new-menu]"
    assert_no_selector "[data-testid=vault-upload-form]"
    assert_no_selector "[data-testid=vault-select-box]"
    assert_selector "[data-testid=pt-bookmark]"
  end

  test "le même parcours, pour un MEMBRE, garde tous ses gestes" do
    sign_in_as @member

    visit message_board_path(@board, ancienne: 1)
    assert_selector "a[href$='/messages/new']", wait: SERVER_WAIT
    assert_selector "[data-testid=mb-edit-categories]"

    visit todoset_path(@todoset, ancienne: 1)
    assert_selector "[data-testid=todoset-new-list]", wait: SERVER_WAIT

    visit vault_path(@vault, ancienne: 1)
    assert_selector "[data-testid=vault-new-menu]", wait: SERVER_WAIT
    assert_no_selector "[data-testid=pt-lecture-seule]"
  end
end
