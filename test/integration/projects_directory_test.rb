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

  test "l'annuaire liste TOUS les projets du hub, y compris ceux dont on n'est pas membre" do
    get projects_directory_path
    assert_response :success
    assert_match "Academy 2026-2027", response.body, "c'est tout le propos : pas de projet secret"
    assert_match "Place du village", response.body
    assert_match "Pépinière-école", response.body
  end

  test "les projets sont groupés : le dossier d'abord, le type ensuite" do
    get projects_directory_path
    assert_select "[data-testid=annuaire-groupe][data-group=folder-#{@dossier.id}]", 1
    assert_select "[data-testid=annuaire-groupe][data-group=kind-circle]", 1
  end

  test "les archivés sont dans une section repliée, la corbeille n'est nulle part" do
    get projects_directory_path
    assert_select "[data-testid=annuaire-archives]", 1
    assert_match "Hortifolies 2025", response.body
    assert_no_match(/Doublon/, response.body, "#807 — un projet jeté n'est visible de personne")
  end

  test "chaque carte porte son badge d'état" do
    get projects_directory_path
    badges = css_select("[data-testid=annuaire-badge]").map { |n| n.text.strip }
    assert_includes badges, "Membre"
    assert_includes badges, "Ouvert à tous"
    assert_includes badges, "Lecture seule"
    assert_includes badges, "Archivé"
  end

  test "le champ de filtre et la bascule Mes projets / Tous sont là" do
    get projects_directory_path
    assert_select "[data-testid=annuaire-filtre]", 1
    assert_select "[data-testid=annuaire-scope-all][data-state=on]", 1
    assert_select "[data-testid=annuaire-scope-mine]", 1
  end

  test "la bascule « Mes projets » ne rend que les miens" do
    get projects_directory_path(scope: "mine")
    assert_response :success
    assert_match "Pépinière-école", response.body
    assert_no_match(/Academy 2026-2027/, response.body)
  end

  test "le tri met mes projets en tête, DANS leur groupe" do
    get projects_directory_path
    # Le rangement prime sur le tri : les dossiers passent avant les groupes de
    # type (un rangement explicite avant un rangement déduit). « Les projets dont
    # on est membre d'abord » se joue donc DANS un groupe, pas au travers.
    groupe = css_select("[data-testid=annuaire-groupe][data-group=kind-circle] [data-testid=annuaire-carte]")
    ids = groupe.map { |n| n["data-project-id"].to_i }
    assert_equal @mien.id, ids.first, "« les projets dont on est membre d'abord »"
  end

  test "aucune fuite inter-hubs : le projet d'un autre hub n'est pas dans l'annuaire" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Horta comestible", kind: "circle",
                               creator: @proprio, access: "all_access")
    get projects_directory_path
    assert_no_match(/Horta comestible/, response.body)
    assert_not_nil ailleurs
  end

  # ── ISC-1074 — LA PAGE D'ACCUEIL NE BOUGE PAS ──────────────────────────────
  #
  # Demande explicite de Michael. Si ce test rougit, ce n'est pas le test qu'il
  # faut corriger : c'est que quelqu'un a élargi l'accueil.
  test "la page d'accueil ne montre TOUJOURS que mes projets" do
    get root_path
    assert_response :success
    assert_match "Pépinière-école", response.body
    assert_match "Place du village", response.body, "un all_access reste de la spine"
    assert_no_match(/Academy 2026-2027/, response.body,
                    "« sur la homepage, l'utilisateur ne doit pas être perdu avec les autres projets »")
  end

  test "l'accueil porte la porte de l'annuaire, sans y faire entrer un seul projet" do
    get root_path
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
      board_mien = @mien.install_tool!(kind: "message_board", creator: @proprio).root_recording
      Recording.compose!(bucket: @mien, creator: @proprio, parent: board_mien,
                         recordable: Message.new, title: "Chrysanthème partagé")
    end

    get search_path(q: "Chrysanthème")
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

    get everything_path
    assert_response :success
    assert_no_match(/Rhododendron confidentiel/, response.body)
  end

  private

  def creer(nom, access:, folder: nil)
    Project.create!(hub: @hub, name: nom, kind: "circle", creator: @proprio,
                    access: access, folder: folder).tap do |projet|
      projet.project_memberships.find_or_create_by!(user: @proprio)
    end
  end
end
