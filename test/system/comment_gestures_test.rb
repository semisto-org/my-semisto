require "application_system_test_case"

# #739 — le geste RÉEL au navigateur sur un commentaire : ouvrir le ···,
# corriger le corps dans l'éditeur riche, réagir par la grille. Le contrat DOM
# est couvert par l'intégration ; ici on vérifie que le menu s'OUVRE vraiment,
# que l'éditeur Lexxy prend la frappe et que le tour complet aboutit en base.
class CommentGesturesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Le hub COURANT par défaut : la session du navigateur n'a pas de porte de
    # bascule à visiter en GET.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Semis")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                               recordable: Todo.new, title: "Trier les graines")
    @comment = @todo.comment!(creator: @user, body: "<div>Première version</div>")
    sign_in_as @user
  end

  # Le ··· est caché jusqu'au survol de la ligne (`opacity: 0`), et Chrome
  # considère un élément à opacité nulle comme NON affiché : Capybara ne le
  # trouve donc pas « visible ». On le clique par le DOM ; la règle CSS de
  # `application.css` (`:has([aria-expanded="true"])`) découvre alors le panneau,
  # et la suite du test se fait sur du visible pour de bon.
  # #1350 — c'est `js_click` : même `find`, même `.click()` scripté, et le socle
  # y ajoute le garde de hit-testing (#1073) et la reprise (#1344).
  def open_comment_menu
    js_click "[data-testid=comment-menu]", visible: :all
    assert_selector "[data-testid=comment-menu-panel]", visible: true
  end

  test "le ··· s'ouvre et porte les gestes relevés" do
    visit todo_path(@todo, ancienne: 1)
    assert_selector "##{"comment_#{@comment.id}"}"
    open_comment_menu
    assert_selector "[data-testid=comment-menu-panel]", visible: true
    # La grille de réaction, puis les actions dans l'ordre du relevé.
    assert_selector "[data-testid=comment-boost-emoji]", count: Boost::QUICK_MENU.size
    assert_selector "[data-testid=comment-edit-form]"
    assert_selector "[data-testid=comment-bookmark]"
    assert_no_selector "[data-testid=comment-bubble-preset]" # « Remonter » supprimé (2026-11-16)
    assert_selector "[data-testid=comment-copy-link]"
    assert_selector "[data-testid=comment-notified]"
    assert_selector "[data-testid=comment-trash]"
    screenshot_fullpage("739-comment-menu")
  end

  test "corriger son commentaire depuis le menu — le corps change en base et à l'écran" do
    visit todo_path(@todo, ancienne: 1)
    open_comment_menu
    assert_selector "[data-testid=comment-edit-field]", visible: true
    # Lexxy est un custom element bâti sur Lexical : sa valeur se pose par le
    # SETTER de l'élément, qui reconcilie l'arbre visible ET le champ caché que
    # le formulaire envoie. Écrire dans le contenteditable à la main le fait
    # diverger de l'arbre Lexical, et la reconciliation suivante explose
    # (`replaceChild ... not a child of this node`) — attrapé au navigateur.
    page.execute_script(<<~JS)
      const editor = document.querySelector("[data-testid=comment-edit-field]")
      editor.value = "<div>Version corrigée au navigateur</div>"
    JS
    js_submit "[data-testid=comment-edit-submit]"
    # #1190 — ON ATTEND LE CORPS RENDU, PAS « UN TEXTE QUELQUE PART ».
    # `assert_text` fouille la page ENTIÈRE, et l'éditeur qu'on vient de remplir
    # porte déjà ces mots : l'assertion était donc vraie AVANT que le serveur
    # ait répondu, et la lecture en base qui suit perdait la course sous trois
    # workers (rouge intermittent relevé sur `main` le 2026-09-10). Le corps
    # rendu, lui, ne peut venir que du serveur — c'est le fait qu'on guette.
    #
    # L'enregistrement revient à la page de la tâche, que l'app redirige vers son écran React :
    # on le constate, puis on relit le corps rendu sur la page v1 (`?ancienne=1`).
    assert_current_path %r{\A/app/projects/#{@project.id}/todos/#{@todo.id}}, wait: ATTENTE_SERVEUR
    assert_includes @comment.reload.recordable.body.to_s, "Version corrigée au navigateur"
    visit todo_path(@todo, ancienne: 1)
    assert_selector "[data-testid=comment-body]", text: "Version corrigée au navigateur"
    screenshot_fullpage("739-comment-edited")
  end

  test "réagir depuis la grille pose une chip avec l'avatar du booster" do
    visit todo_path(@todo, ancienne: 1)
    open_comment_menu
    # Le premier emoji de la grille — le jeu vient de Boost::QUICK_MENU, jamais
    # d'un littéral dans la vue.
    first("[data-testid=comment-boost-emoji]").click
    assert_selector "[data-testid=comment-boost-chip]"
    assert_equal Boost::QUICK_MENU.first, @comment.boosts.reload.sole.content
    # Et le retrait de SON boost est offert sur la chip.
    # Le ✕ ne se découvre qu'au survol de SA pastille (`hidden` + `group-hover/chip`) :
    # présent au DOM, invisible au repos — c'est le dessin, pas un manque.
    assert_selector "[data-testid=comment-boost-remove]", visible: :all
  end
  # #782 — le geste RÉEL de mise à la corbeille : la ligne disparaît en place et
  # l'écran ne bouge pas. C'est la seule preuve qui compte pour ce défaut — le
  # commentaire jeté restait rendu, et la redirection quittait la page.
  test "mettre un commentaire à la corbeille le retire en place, sans changer d'URL" do
    other = @todo.comment!(creator: @user, body: "<div>Celui qui reste</div>")
    visit todo_path(@todo, ancienne: 1)
    assert_selector "#comment_#{@comment.id}"
    screenshot_fullpage("782-comment-thread-before")

    departure = current_path
    # Deux commentaires au fil : on vise le ··· DE CELUI-CI, pas le premier venu.
    # #1350 — la ligne n'est plus tenue en variable : chaque geste part de son
    # propre sélecteur, donc de sa propre capture, et `js_click` porte la reprise.
    js_click "#comment_#{@comment.id} [data-testid=comment-menu]", visible: :all
    # Le `turbo_confirm` du geste (règle Michael du 2026-08-05) : on l'accepte,
    # plutôt que de retirer la confirmation pour rendre le test plus facile.
    accept_confirm { find("#comment_#{@comment.id} [data-testid=comment-trash]", visible: :all).click }

    assert_no_selector "#comment_#{@comment.id}"
    assert_selector "#comment_#{other.id}", visible: :all
    assert_equal departure, current_path, "l'écran ne bouge pas : aucune navigation"
    assert_equal "trashed", @comment.reload.status
    screenshot_fullpage("782-comment-thread-after")
  end
end
