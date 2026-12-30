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
    list = Recording.compose!(bucket: @secret, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Réunions")
    @tache = Recording.compose!(bucket: @secret, creator: @user, parent: list,
                                recordable: Todo.new, title: "Réunion Academy du 9 septembre")
  ensure
    Current.user = nil
  end

  # L'annuaire lui-même (liste, groupes, filtre) est devenu la vue « Tous les projets » de l'écran React :
  # ses règles sont tenues par `api_my_projects_test` et `Projets.test.tsx`. Ce qui reste ici, et que seul
  # un navigateur prouve, est la lecture seule d'un projet dont on n'est pas membre, sur sa page v1.
  test "un projet lu sans en être membre s'ouvre en lecture seule, sans aucune affordance d'écriture" do
    sign_in_as @lecteur

    visit project_path(@secret, ancienne: 1)
    assert_selector "[data-testid=project-readonly-banner]"
    assert_text "Vous consultez ce projet en lecture seule"
    # Aucune affordance d'écriture : ni « Ajouter un outil », ni le ··· des réglages.
    assert_no_selector "[data-testid=add-tool-trigger]"
    assert_no_selector "[data-testid=project-settings-menu]"
    screenshot_fullpage("1170-projet-lecture-seule")
  end

  test "le bookmark, lui, passe — la seule écriture tolérée" do
    sign_in_as @lecteur

    visit todo_path(@tache, ancienne: 1)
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

  def creer(name, access:, folder: nil)
    Project.create!(hub: @hub, name: name, kind: "circle", creator: @user,
                    access: access, folder: folder).tap do |project|
      project.project_memberships.find_or_create_by!(user: @user)
    end
  end
end
