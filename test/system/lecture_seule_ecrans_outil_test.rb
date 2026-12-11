require "application_system_test_case"

# ── #1204 — TROIS ÉCRANS D'OUTIL, VUS PAR UN LECTEUR NON MEMBRE ──────────────
#
# Le banc d'intégration (`gestes_decriture_lecture_seule_test`) balaye TOUS les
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
class LectureSeuleEcransOutilTest < ApplicationSystemTestCase
  setup do
    @proprio = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @proprio, hub: @hub) { |m| m.role = "admin" }
    Membership.find_or_create_by!(user: @lecteur, hub: @hub) { |m| m.role = "member" }

    # #1042 — LE MEMBRE DU BANC EST UN UTILISATEUR NEUF, adhérent d'UN SEUL hub.
    # `users(:one)` appartient aux deux hubs des fixtures et l'ordre de ses
    # adhésions dépend d'identifiants hachés : `sign_in_as` pouvait le déposer en
    # Catalogne pendant que le décor vivait en Wallonie, et l'écran d'outil
    # répondait alors 404 — un rouge qui accuse la vue pour une raison de hub.
    # Mesuré une fois sur ce banc ; corrigé à la racine plutôt que réessayé.
    @membre = User.create!(email_address: "membre-1204@example.com", password: "password",
                           full_name: "Margot Membre")
    Membership.create!(user: @membre, hub: @hub, role: "member")

    Current.user = @proprio
    @projet = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "circle",
                              creator: @proprio, access: "invite_only")
    @projet.project_memberships.find_or_create_by!(user: @proprio)
    @projet.project_memberships.find_or_create_by!(user: @membre)

    @board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @proprio).root_recording
    Recording.compose!(bucket: @projet, creator: @proprio, parent: @board,
                       recordable: Message.new(body: "Le programme se cale cette semaine."),
                       title: "Réunion du 9 septembre")

    @todoset = @projet.install_tool!(kind: "todoset", creator: @proprio).root_recording
    liste = Recording.compose!(bucket: @projet, creator: @proprio, parent: @todoset,
                               recordable: Todolist.new, title: "Préparer le cursus")
    Recording.compose!(bucket: @projet, creator: @proprio, parent: liste,
                       recordable: Todo.new, title: "Écrire le programme")

    @vault = @projet.install_tool!(kind: "vault", creator: @proprio).root_recording
    Recording.compose!(bucket: @projet, creator: @proprio, parent: @vault,
                       recordable: Document.new, title: "Charte du verger")
  ensure
    Current.user = nil
  end

  test "un lecteur non membre parcourt trois écrans d'outil sans un seul geste d'écriture" do
    sign_in_as @lecteur

    # ── 1. MESSAGES ────────────────────────────────────────────────────────────
    visit message_board_path(@board, ancienne: 1)
    assert_text "Réunion du 9 septembre", wait: ATTENTE_SERVEUR
    assert_no_selector "a[href$='/messages/new']"
    # « Modifier les catégories… » : un écran de gestion dont l'URL ne dit rien.
    assert_no_selector "[data-testid=mb-edit-categories]"
    assert_selector "[data-testid=pt-bookmark]"
    assert_selector "[data-testid=pt-lecture-seule]"

    # ── 2. TO-DOS ──────────────────────────────────────────────────────────────
    visit todoset_path(@todoset, ancienne: 1)
    assert_text "Préparer le cursus", wait: ATTENTE_SERVEUR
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
    assert_text "Charte du verger", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=vault-new-menu]"
    assert_no_selector "[data-testid=vault-upload-form]"
    assert_no_selector "[data-testid=vault-select-box]"
    assert_selector "[data-testid=pt-bookmark]"
  end

  test "le même parcours, pour un MEMBRE, garde tous ses gestes" do
    sign_in_as @membre

    visit message_board_path(@board, ancienne: 1)
    assert_selector "a[href$='/messages/new']", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=mb-edit-categories]"

    visit todoset_path(@todoset, ancienne: 1)
    assert_selector "[data-testid=todoset-new-list]", wait: ATTENTE_SERVEUR

    visit vault_path(@vault, ancienne: 1)
    assert_selector "[data-testid=vault-new-menu]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=pt-lecture-seule]"
  end
end
