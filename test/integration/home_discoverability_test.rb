require "test_helper"

# L'accueil, comparé au leur le 2026-08-02.
#
# Leur colonne de gauche : « Welcome, Michael », puis « Make a new project »,
# « Invite people to the account », « Adminland ». Au centre, sous le nom du
# compte : **« Press Shift+J anytime to search or jump »**.
#
# Le nôtre est par ailleurs plus riche que le leur (salutation contextuelle,
# accès rapides, cartes de projet avec avatars et outils, colonne d'activité).
# Deux choses lui manquaient, toutes deux de découvrabilité : le rappel du
# raccourci de recherche là où l'on atterrit — le nôtre n'était écrit que dans le
# panneau `?`, qu'il faut déjà savoir ouvrir — et l'invitation de personnes.
class HomeDiscoverabilityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Le rappel a QUITTÉ l'accueil (Michael, 2026-10-10) : la phrase « Appuyez
  # sur ⌘J n'importe où… » est devenue un badge à côté du nom de l'outil, dans
  # l'en-tête — donc sur toutes les pages, et cliquable : il ouvre le menu.
  test "le raccourci de recherche est un badge de l'en-tête, plus une phrase de l'accueil" do
    get root_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=jump-menu-trigger] kbd[data-testid=jump-hint]", 1
    assert_not_includes response.body, "pour chercher ou sauter", "plus de phrase-rappel dans la page"

    get calendar_path(ancienne: 1)
    assert_select "[data-testid=jump-menu-trigger] kbd[data-testid=jump-hint]", 1
  end

  # Le libellé suit le CLAVIER de la personne : « ⌘J » sur Mac, « Ctrl+J »
  # ailleurs. Écrire « Cmd+J » sur un PC désigne une touche qui n'existe pas.
  test "le raccourci s'écrit selon le clavier" do
    get root_path(ancienne: 1), headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)" }
    assert_select "[data-testid=jump-hint]", text: "⌘J"

    get root_path(ancienne: 1), headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" }
    assert_select "[data-testid=jump-hint]", text: "Ctrl+J"
  end

  # « Inviter des personnes » a QUITTÉ l'accueil (Michael, 2026-09-09 : « je sais
  # où aller »). L'action n'était offerte qu'aux admins — c'est-à-dire aux seules
  # personnes qui connaissent déjà l'écran des membres du hub : elle ne
  # découvrait rien pour personne. Ce qui se prouve désormais, c'est son ABSENCE
  # de l'accueil et l'intégrité du chemin qui reste.
  test "l'accueil ne propose plus d'inviter — même à un admin" do
    Membership.find_by(user: @user, hub: @hub)&.update!(role: "admin")

    get root_path(ancienne: 1)
    assert_select "[data-testid=home-invite-people]", 0

    # Le chemin n'a pas disparu, il a seulement quitté cet écran.
    get hub_settings_people_path
    assert_redirected_to "/app/hub/reglages/personnes"
  end

  # ── Le QG a sa place à part (Michael, 2026-09-09) ─────────────────────────
  #
  # « Le projet Semisto HQ est très important et je pense que les utilisateurs
  # vont le louper. Il devrait être séparé de tous les autres projets, même
  # s'il est marqué comme favori. » Ce qui se prouve : il a SON bandeau, et il
  # n'apparaît PLUS dans la grille — étoilé compris, sinon la promesse « séparé
  # de tous les autres » tombe au premier clic sur l'étoile.
  test "le QG prend son bandeau et quitte la grille des projets" do
    qg = @hub.ensure_hq!(@user)

    get root_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=home-hq-band]", 1 do |(bandeau)|
      assert_equal project_path(qg), bandeau["href"]
    end
    assert_select "[data-testid=project-card-#{qg.id}]", 0,
      "le QG ne se rend pas aussi en carte : une seule place, la sienne"
  end

  test "étoiler le QG ne le fait pas retomber dans les favoris" do
    qg = @hub.ensure_hq!(@user)
    qg.project_memberships.find_or_create_by!(user: @user).update!(starred: true)

    get root_path(ancienne: 1)
    assert_select "[data-testid=home-hq-band]", 1
    assert_select "[data-testid=project-card-#{qg.id}]", 0,
      "l'étoile n'a plus d'endroit où le mettre — il reste dans son bandeau"
  end

  # Un hub qui n'a QUE son QG n'a encore aucun projet à montrer : l'état vide
  # doit s'afficher malgré le bandeau, sinon la première invitation à créer un
  # projet ne se voit jamais.
  test "un hub réduit à son QG garde son état vide" do
    @hub.projects.where.not(kind: "hq").find_each { |p| p.update_columns(status: "archived") }
    @hub.ensure_hq!(@user)

    get root_path(ancienne: 1)
    assert_select "[data-testid=home-hq-band]", 1
    # Assertion structurelle : le texte accentué traverse `response.body` échappé.
    assert_select "[data-testid=empty-state]", 1
    assert_select "[data-testid=empty-action][href='#{new_project_path}']", 1
  end

  # H3 (article 1159) — la rangée de l'accueil porte les quatre vues
  # transversales du compte, dans l'ordre de l'article : Activité · Calendrier ·
  # Rapports · La totale. Et RIEN d'autre : Recherche répétait le rappel ⌘J posé
  # juste au-dessus (H1), Tâches répétait le tray « Tâches » du My bar. L'égalité
  # stricte de la liste épingle les trois choses d'un coup — présence, ordre,
  # absence d'intrus (assertion structurelle : des href, jamais du texte
  # accentué — il traverse `response.body` échappé).
  # #1170 (ISC-1075) — ELLES SONT CINQ DEPUIS LE 2026-09-11, et c'est voulu.
  # L'annuaire des projets (« Tous les projets ») est une destination transverse
  # au même titre que les quatre autres : sans porte dans la nav, l'écran que
  # Michael a demandé le 2026-09-09 (« un annuaire agréable à parcourir est
  # idéal ») n'existerait que depuis un bandeau de lecture seule qu'on n'atteint
  # qu'en cliquant sur un lien profond. La liste reste STRICTE — présence, ordre,
  # absence d'intrus — et l'annuaire prend la fin, après les quatre de l'article.
  # Ce que #1170 NE fait PAS : ajouter un seul projet aux listes de l'accueil
  # (ISC-1074, `projects_directory_test`).
  test "la nav rapide de l'accueil porte les destinations transverses, dans leur ordre" do
    get root_path(ancienne: 1)
    assert_response :success

    assert_select "nav[data-testid=home-quick-nav]", 1 do |(nav)|
      hrefs = css_select(nav, "a").map { |a| a["href"] }
      assert_equal [ activity_path, calendar_path, projects_directory_path ], hrefs
    end
  end

  # 2026-10-28 (Michael) — Reporting et La totale quittent la nav rapide, même
  # pour les comptes en avant-première (ils restent dans le menu du compte).
  test "Reporting et La totale ne sont plus dans la nav rapide, même en avant-première" do
    @user.update_columns(email_address: User::PREVIEW_EMAILS.first)
    get root_path(ancienne: 1)
    assert_select "nav[data-testid=home-quick-nav]", 1 do |(nav)|
      hrefs = css_select(nav, "a").map { |a| a["href"] }
      assert_equal [ activity_path, calendar_path, projects_directory_path ], hrefs
    end
  end
end
