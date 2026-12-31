require "test_helper"

# ── #1170 (ISC-1073/1074/1075) — L'ANNUAIRE, ET LES DEUX ÉCRANS QUI NE BOUGENT PAS
#
# Michael, le 2026-09-09 : « un annuaire agréable à parcourir est idéal » — mais
# aussi « sur la homepage, l'utilisateur ne doit pas être perdu avec les autres
# projets » et « la recherche doit chercher dans les projets dont on est membre +
# les projets accessibles à tout le hub ».
#
# Ce banc tient les trois ensemble, parce qu'ils se tiennent : l'annuaire n'a de
# sens QUE parce que l'accueil et la recherche, eux, sont restés étroits.
class ProjectsDirectoryTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @proprio = users(:one)
    @lecteur = users(:two)
    Membership.find_or_create_by!(user: @lecteur, hub: @hub) { |m| m.role = "member" }

    @dossier = Folder.create!(hub: @hub, name: "Pôle Academy", icon: "🎓")

    @secret = creer("Academy 2026-2027", access: "invite_only", folder: @dossier)
    @ouvert = creer("Place du village", access: "all_access")
    @mien = creer("Pépinière-école", access: "invite_only")
    @mien.project_memberships.find_or_create_by!(user: @lecteur)
    @archive = creer("Hortifolies 2025", access: "invite_only")
    @archive.update!(status: "archived")
    @jete = creer("Doublon", access: "all_access")
    @jete.update!(status: "trashed", trashed_at: Time.current)

    sign_in_as @lecteur
    post switch_hub_path(@hub)
  end

  # ── L'annuaire ──────────────────────────────────────────────────────────────
  #
  # La page v1 est devenue la vue « Tous les projets » de l'écran React (`/app/projects?view=all`). Ce
  # que l'annuaire v1 prouvait vit désormais là où les règles sont écrites :
  #   · tous les projets du hub, y compris ceux dont on n'est pas membre ; archivés marqués ; ni
  #     corbeille ni gabarit ; mes projets d'abord ; aucun projet d'un hub qu'on n'a pas
  #       -> `api_my_projects_test` (« tous les projets », « ni corbeille ni gabarit », « rien d'un hub… »)
  #   · le dossier d'abord (ordre posé à la main, groupe absent s'il est vide), le type ensuite, les
  #     badges Membre / Ouvert à tous / Lecture seule / Archivé, la bascule Mes projets / Tous
  #       -> `api_my_projects_test` (« les dossiers et les types de l'annuaire », « le badge… ») et
  #          `Projets.test.tsx` (« l'annuaire : « Tous les projets » range par dossier… »)
  #   · le filtre au clavier (nom et description, sans accents) -> `Projets.test.tsx`
  test "l'annuaire redirige vers la vue « Tous les projets » de l'écran React ; « Mes projets » vers sa vue par défaut" do
    get projects_directory_path
    assert_redirected_to "/app/projects?view=all"
    get projects_directory_path(scope: "mine")
    assert_redirected_to "/app/projects"
    get projects_directory_path(scope: "n-importe-quoi")
    assert_redirected_to "/app/projects?view=all"
  end

  test "l'annuaire garde sa porte : sans connexion, la page demande l'identification au lieu de rediriger vers l'app" do
    sign_out
    get projects_directory_path
    assert_redirected_to new_session_path
  end

  # ── ISC-1074 — LA PAGE D'ACCUEIL NE BOUGE PAS ──────────────────────────────
  #
  # Demande explicite de Michael. Si ce test rougit, ce n'est pas le test qu'il
  # faut corriger : c'est que quelqu'un a élargi l'accueil.
  test "la page d'accueil ne montre TOUJOURS que mes projets" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_match "Pépinière-école", response.body
    assert_match "Place du village", response.body, "un all_access reste de la spine"
    assert_no_match(/Academy 2026-2027/, response.body,
                    "« sur la homepage, l'utilisateur ne doit pas être perdu avec les autres projets »")
  end

  test "l'accueil porte la porte de l'annuaire, sans y faire entrer un seul projet" do
    get root_path(ancienne: 1)
    assert_select "[data-testid=home-quick-nav] a[href=?]", projects_directory_path, 1
  end

  # ── ISC-1073 — LA RECHERCHE NE S'ÉLARGIT PAS ───────────────────────────────
  #
  # Demande explicite de Michael, consignée pour que personne ne « corrige » ça
  # plus tard en croyant à un oubli : la recherche cherche dans les projets dont
  # on est MEMBRE, plus ceux ouverts à tout le hub — et pas dans ceux qu'on peut
  # seulement lire.
  test "un recording d'un projet lisible-non-membre est ABSENT des résultats de recherche" do
    # La préparation écrit AU NOM DU PROPRIÉTAIRE : depuis #1170 la garde du modèle
    # lit `Current.user`, et le banc est connecté en lecteur. Poser le décor sous
    # l'identité du lecteur lèverait `Project::ReadOnlyAccess` — ce qui est
    # exactement ce qu'on veut ailleurs.
    ecrire_en_tant_que(@proprio) do
      board = @secret.install_tool!(kind: "message_board", creator: @proprio).root_recording
      Recording.compose!(bucket: @secret, creator: @proprio, parent: board,
                         recordable: Message.new, title: "Chrysanthème confidentiel")
      board_mine = @mien.install_tool!(kind: "message_board", creator: @proprio).root_recording
      Recording.compose!(bucket: @mien, creator: @proprio, parent: board_mine,
                         recordable: Message.new, title: "Chrysanthème partagé")
    end

    get search_path(ancienne: 1, q: "Chrysanthème")
    assert_response :success
    assert_match "Chrysanthème partagé", response.body
    assert_no_match(/Chrysanthème confidentiel/, response.body, "la recherche ne s'élargit pas — ISC-1073")
  end

  test "La totale n'est pas élargie non plus" do
    ecrire_en_tant_que(@proprio) do
      board = @secret.install_tool!(kind: "message_board", creator: @proprio).root_recording
      Recording.compose!(bucket: @secret, creator: @proprio, parent: board,
                         recordable: Message.new, title: "Rhododendron confidentiel")
    end

    get everything_path(ancienne: 1)
    assert_response :success
    assert_no_match(/Rhododendron confidentiel/, response.body)
  end

  private

  def creer(name, access:, folder: nil)
    Project.create!(hub: @hub, name: name, kind: "circle", creator: @proprio,
                    access: access, folder: folder).tap do |project|
      project.project_memberships.find_or_create_by!(user: @proprio)
    end
  end
end
