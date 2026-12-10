require "application_system_test_case"

# ── #1170 (ISC-1071/1075) — L'ANNUAIRE ET LA LECTURE SEULE, DANS UN VRAI NAVIGATEUR
#
# Deux choses que seul un navigateur prouve : le filtre au clavier (il est
# CLIENT — il réduit ce qui est rendu, il ne recharge rien) et le fait qu'un
# lecteur non membre pose bien un bookmark sur un projet qu'il n'a pas le droit
# d'écrire. Le reste de la frontière est tenu au modèle et prouvé par
# `project_read_only_test`.
#
# Sert aussi de source aux captures de la PR (desktop 1440 + mobile).
class ProjectsDirectoryTest < ApplicationSystemTestCase
  setup do
    # Le hub est NOMMÉ, jamais déduit de « la première adhésion ». `users(:one)`
    # est membre des DEUX hubs des fixtures, et l'ordre de ses adhésions dépend
    # d'identifiants hachés : le décor pouvait atterrir en Catalogne pendant que
    # la connexion du lecteur, elle, tombait en Wallonie — d'où un annuaire vide
    # et un message introuvable. Un banc système ne peut pas poser le hub par
    # `switch_hub_path` (il n'a pas de `post`), donc il le choisit ici.
    @user = users(:one)
    @hub = hubs(:wallonie)
    @lecteur = users(:two)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "admin" }
    Membership.find_or_create_by!(user: @lecteur, hub: @hub) { |m| m.role = "member" }

    Current.user = @user
    @dossier = Folder.create!(hub: @hub, name: "Pôle Academy", icon: "🎓")
    @secret = creer("Academy 2026-2027", access: "invite_only", folder: @dossier)
    @secret.update!(description: "Le cursus long, de la conception à la pépinière.")
    creer("Place du village", access: "all_access")
    @mien = creer("Pépinière-école", access: "invite_only")
    @mien.project_memberships.find_or_create_by!(user: @lecteur)
    creer("Hortifolies 2025", access: "invite_only").update!(status: "archived")

    # Une tâche, pas un message : la page v1 d'un message d'un projet ordinaire est celle de l'app React
    # (#293) ; celle d'une tâche reste servie, avec le même bookmark de la barre permanente.
    todoset = @secret.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    liste = Recording.compose!(bucket: @secret, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Réunions")
    @tache = Recording.compose!(bucket: @secret, creator: @user, parent: liste,
                                recordable: Todo.new, title: "Réunion Academy du 9 septembre")
  ensure
    Current.user = nil
  end

  test "l'annuaire se parcourt, se filtre, et mène à un projet lu sans en être membre" do
    sign_in_as @lecteur

    visit projects_directory_path
    assert_text "Tous les projets"
    assert_selector "[data-testid=annuaire-carte]", minimum: 3
    assert_text "Academy 2026-2027"
    captures_annuaire = screenshot_fullpage("1170-annuaire")
    assert File.exist?(captures_annuaire[:desktop])

    # Le filtre au clavier : CLIENT, sur la liste déjà rendue. Ce qui le prouve,
    # c'est que les cartes disparaissent sans que la page ne navigue.
    fill_in_via_js("[data-testid=annuaire-filtre]", "Academy")
    assert_text "Academy 2026-2027"
    assert_no_text "Place du village"
    screenshot_responsive("1170-annuaire-filtre")

    # …et l'annuaire est une PORTE : on ouvre un projet dont on n'est pas membre.
    fill_in_via_js("[data-testid=annuaire-filtre]", "")
    # Clic posé en JS : sous charge, un clic synthétique sur une carte se perd en
    # headless (parade maison, cf. `js_click` ailleurs dans le banc). L'événement
    # reste un VRAI clic — c'est bien Turbo qui navigue.
    # #1350 — c'est `js_click` : même `find`, même `.click()` scripté.
    js_click "[data-testid=annuaire-carte][data-project-id='#{@secret.id}']"

    assert_selector "[data-testid=project-readonly-banner]"
    assert_text "Vous consultez ce projet en lecture seule"
    # Aucune affordance d'écriture : ni « Ajouter un outil », ni le ··· des réglages.
    assert_no_selector "[data-testid=add-tool-trigger]"
    assert_no_selector "[data-testid=project-settings-menu]"
    screenshot_fullpage("1170-projet-lecture-seule")
  end

  test "le bookmark, lui, passe — la seule écriture tolérée" do
    sign_in_as @lecteur

    visit todo_path(@tache)
    assert_text "Réunion Academy du 9 septembre"
    # Ni composeur de commentaire, ni boost — la lecture seule ne propose rien.
    assert_no_selector "[data-testid=comment-form]"
    assert_no_selector "[data-testid=boost-composer]"

    # #1350 — c'est `js_click` : même `find`, même `.click()` scripté.
    js_click "[data-testid=pt-bookmark] button, [data-testid=pt-bookmark]"
    assert_selector "[data-testid=pt-bookmark][data-state=on]"
    screenshot_responsive("1170-bookmark-lecture-seule")
    assert @tache.reload.bookmarked?(@lecteur)
  end

  private

  # Le champ est un `input` nu piloté par Stimulus : on pose la valeur et on
  # déclenche `input`, comme `js_fill` ailleurs dans le banc — un clic ou une
  # frappe se perdent sous charge en headless.
  def fill_in_via_js(selecteur, valeur)
    page.execute_script(<<~JS, find(selecteur), valeur)
      arguments[0].value = arguments[1];
      arguments[0].dispatchEvent(new Event("input", { bubbles: true }));
    JS
  end

  def creer(nom, access:, folder: nil)
    Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user,
                    access: access, folder: folder).tap do |projet|
      projet.project_memberships.find_or_create_by!(user: @user)
    end
  end
end
