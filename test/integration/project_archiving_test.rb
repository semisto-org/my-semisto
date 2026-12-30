require "test_helper"

# L'archivage sauvable (constat Michael 2026-08-04, « Flaya », prod).
#
# Trois défauts tressés : (1) la validation `academy_status` s'appliquait à
# TOUS les kinds — 91 projets prod porteurs du statut retiré « idea » (des
# imports jamais ratissés par la migration du 2026-07-14, scopée academy)
# refusaient TOUTE modification, archivage compris ; (2) l'échec était MUET
# (`update!` → 500 que Turbo avale) — « rien ne me montre qu'il est archivé »
# parce que rien ne montrait que l'archivage avait échoué ; (3) les projets
# archivés n'avaient AUCUNE surface : ni liste, ni désarchivage.
class ProjectArchivingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Le bug Flaya : un design porteur du statut academy retiré « idea » (la voie
  # des imports écrit hors validation) doit pouvoir s'archiver.
  test "un projet non-academy au statut academy hérité s'archive" do
    flaya = Project.create!(hub: @hub, name: "Flaya test", kind: "design",
                            access: "all_access", creator: @user)
    flaya.update_columns(academy_status: "idea")

    patch project_path(flaya), params: { project: { status: "archived" } }

    assert_redirected_to project_path(flaya)
    assert_equal "archived", flaya.reload.status
  end

  # 2026-10-28 (Michael) — « quand on met un projet à jour, on s'attend à y
  # revenir ». Les réglages d'un projet ARCHIVÉ renvoyaient à l'accueil : la
  # redirection partait vers l'accueil pour tout projet non actif, et pas
  # seulement quand on venait de l'archiver.
  test "mettre à jour un projet archivé ramène à sa page, pas à l'accueil" do
    range = Project.create!(hub: @hub, name: "Range", kind: "design", access: "all_access", creator: @user)
    range.update!(status: "archived")

    patch project_path(range), params: { project: { name: "Rangé", nova_watch: "1" } }

    assert_redirected_to project_path(range)
    assert_equal "Rangé", range.reload.name
    assert_equal "archived", range.status
  end

  test "les réglages d'un projet actif ramènent à sa page, onglets compris" do
    project = Project.create!(hub: @hub, name: "Verger", kind: "design", access: "all_access", creator: @user)
    project.project_memberships.find_or_create_by!(user: @user)
    tool = project.install_tool!(kind: "todoset", name: nil, creator: @user)

    patch project_path(project), params: { project: { name: "Verger Est" },
                                          tabs: { tool.id.to_s => { position: "0", name: "Chantier", enabled: "1" } } }

    assert_redirected_to project_path(project)
  end

  # 2026-10-28 (Michael) — archiver laisse sur le projet, qui le dit et offre
  # « Désarchiver » sans repasser par le ···.
  test "archiver ramène au projet, qui dit Projet archivé et offre Désarchiver" do
    project = Project.create!(hub: @hub, name: "Verger", kind: "design", access: "all_access", creator: @user)
    project.project_memberships.find_or_create_by!(user: @user)

    patch project_path(project), params: { project: { status: "archived" } }
    assert_redirected_to project_path(project)
    assert_equal I18n.t("flash.projects.archived"), flash[:notice]

    get project_path(project, ancienne: 1)
    assert_select "[data-testid=project-archived-banner]", text: /#{I18n.t("ui.projet_archive")}/
    assert_select "[data-testid=project-archived-banner] form[action=?]", project_path(project), 1

    patch project_path(project), params: { project: { status: "active" } }
    assert_equal "active", project.reload.status
  end

  # Le 500 muet : quand une validation refuse, l'écran doit le DIRE.
  test "un update refusé revient avec l'erreur au lieu d'un 500" do
    project = Project.create!(hub: @hub, name: "Verger", kind: "circle",
                             access: "all_access", creator: @user)

    patch project_path(project), params: { project: { status: "banane" } },
          headers: { "HTTP_REFERER" => project_path(project) }

    assert_redirected_to project_path(project)
    assert flash[:alert].present?, "l'échec doit se dire, pas se taire"
    assert_equal "active", project.reload.status
  end

  test "la page Projets archivés liste les archivés, avec Désarchiver" do
    Project.create!(hub: @hub, name: "Actif", kind: "circle", access: "all_access", creator: @user)
    range = Project.create!(hub: @hub, name: "Range", kind: "circle", access: "all_access", creator: @user)
    range.update!(status: "archived")

    get archives_projects_path
    assert_redirected_to "/app/projects/archives"

    get "/api/v1/my/project_archives"
    assert_response :success
    archives = JSON.parse(response.body)["project_archives"]["archives"]
    assert_equal [ range.id ], archives.map { _1["id"] }
    assert archives.first["peut_desarchiver"], "Désarchiver est offert à qui gère le projet"
  end

  test "désarchiver ramène le projet en actif et là d'où l'on vient" do
    range = Project.create!(hub: @hub, name: "Range", kind: "circle", access: "all_access", creator: @user)
    range.update!(status: "archived")

    patch project_path(range), params: { project: { status: "active" } },
          headers: { "HTTP_REFERER" => archives_projects_path }

    assert_equal "active", range.reload.status
  end

  test "le menu d'un projet archivé propose Désarchiver, pas Archiver" do
    range = Project.create!(hub: @hub, name: "Range", kind: "circle", access: "all_access", creator: @user)
    range.project_memberships.create!(user: @user)
    range.update!(status: "archived")

    get project_path(range, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=project-unarchive]", 1
    assert_select "[data-testid=project-archive]", 0
  end

  test "l'accueil mène aux archivés quand il y en a, et seulement alors" do
    get root_path(ancienne: 1)
    assert_select "[data-testid=home-archived-link]", 0

    range = Project.create!(hub: @hub, name: "Range", kind: "circle", access: "all_access", creator: @user)
    range.update!(status: "archived")

    get root_path(ancienne: 1)
    assert_select "[data-testid=home-archived-link]", 1
  end
end
