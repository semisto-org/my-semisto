require "test_helper"

# #807 — « Archive or Delete », côté Delete. Le modèle savait déjà mettre un
# projet à la corbeille (`Project#trash!`, `STATUSES` contient `trashed`) mais
# AUCUNE porte n'y menait : un projet créé par erreur restait à vie. Pire, la
# seule façon d'y arriver — un `PATCH` forgé sur `status` — l'aurait fait
# disparaître SANS écran de récupération, pour tout le monde.
class ProjectTrashTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)     # admin de Wallonie
    @membre = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @membre, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Verger expérimental", kind: "circle",
                               creator: @admin, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @admin)
    @project.project_memberships.find_or_create_by!(user: @membre)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    @message = Recording.compose!(bucket: @project, creator: @admin, parent: board,
                                  recordable: Message.new, title: "Plan de plantation")

    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # ── Le geste ────────────────────────────────────────────────────────────────
  test "le menu du projet porte la mise à la corbeille, avec sa confirmation" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    bouton = css_select("[data-testid=project-trash]").sole
    formulaire = bouton.ancestors("form").first
    assert_equal move_to_trash_project_path(@project), formulaire["action"]
    assert formulaire["data-turbo-confirm"].present?, "la mise à la corbeille se confirme (règle 2026-08-05)"
    assert_match(/30/, formulaire["data-turbo-confirm"], "la confirmation annonce le délai")
  end

  test "un admin met le projet à la corbeille, avec la date" do
    patch move_to_trash_project_path(@project)
    assert_redirected_to root_path

    @project.reload
    assert_equal "trashed", @project.status
    assert_not_nil @project.trashed_at, "sans date, ni « jeté il y a… » ni purge"
  end

  # ── Le refus ────────────────────────────────────────────────────────────────
  test "un membre du projet qui n'est pas admin du hub ne peut pas corbeiller" do
    sign_in_as @membre
    post switch_hub_path(@hub)

    patch move_to_trash_project_path(@project)
    assert_response :forbidden
    assert_equal "active", @project.reload.status
  end

  # La faille que l'issue nomme : `update` acceptait `status` en vrac.
  test "un PATCH forgé sur status ne met plus un projet à la corbeille" do
    sign_in_as @membre
    post switch_hub_path(@hub)

    patch project_path(@project), params: { project: { status: "trashed" } }
    assert_equal "active", @project.reload.status, "cette porte ne corbeille plus"
  end

  test "l'archivage, lui, passe toujours par update" do
    patch project_path(@project), params: { project: { status: "archived" } }
    assert_equal "archived", @project.reload.status
  end

  # ── La disparition ──────────────────────────────────────────────────────────
  test "le projet corbeillé quitte l'accueil, sa page, et emporte ses recordings" do
    @project.trash!

    get root_path(ancienne: 1)
    assert_response :success
    assert_no_match "Verger expérimental", response.body

    get project_path(@project, ancienne: 1)
    assert_response :not_found, "sa page n'est plus une porte, même pour un admin"

    get edit_project_path(@project, ancienne: 1)
    assert_response :not_found

    # Ses recordings quittent le périmètre visible d'un seul geste : c'est
    # `Project.accessible_to` qui les emporte, pas une seconde règle.
    assert_not_includes Recording.visible_to(@admin, @hub).pluck(:id), @message.id
  end

  test "le projet corbeillé quitte la recherche" do
    get search_path(q: "Plan de plantation")
    assert_response :success
    assert_select "[data-testid=search-result]", 1, "le message est trouvable tant que le projet vit"

    @project.trash!

    get search_path(q: "Plan de plantation")
    assert_response :success
    # Sur les RÉSULTATS, pas sur le corps : la page réaffiche la requête tapée
    # dans son champ de recherche — un `assert_no_match` sur le HTML entier
    # échouerait sur l'écho du formulaire, pas sur une fuite.
    assert_select "[data-testid=search-result]", 0
    assert_select "[data-testid=search-empty]"
  end

  # ── La restauration ─────────────────────────────────────────────────────────
  test "l'Adminland Corbeille liste les projets corbeillés" do
    @project.trash!

    get hub_settings_trash_path
    assert_response :success
    assert_select "[data-testid=hub-trash-project-row]", 1
    assert_match "Verger expérimental", response.body
  end

  test "restaurer depuis l'Adminland rend le projet et son contenu" do
    @project.trash!

    patch hub_settings_restore_trashed_project_path(@project)
    assert_redirected_to hub_settings_trash_path

    @project.reload
    assert_equal "active", @project.status
    assert_nil @project.trashed_at, "restaurer sort aussi de la file de purge"
    assert_includes Recording.visible_to(@admin, @hub).pluck(:id), @message.id

    get project_path(@project, ancienne: 1)
    assert_response :success
  end

  test "un non-admin n'atteint pas la corbeille de l'Adminland" do
    @project.trash!
    sign_in_as @membre
    post switch_hub_path(@hub)

    get hub_settings_trash_path
    assert_response :redirect

    patch hub_settings_restore_trashed_project_path(@project)
    assert_response :redirect
    assert_equal "trashed", @project.reload.status
  end

  # ── Les archives : archivés ET corbeille ────────────────────────────────────
  test "la page des projets archivés montre aussi la corbeille, aux admins" do
    range = Project.create!(hub: @hub, name: "Chantier rangé", kind: "circle", creator: @admin, access: "all_access")
    range.archive!
    @project.trash!

    get "/api/v1/my/project_archives"
    assert_response :success
    corps = JSON.parse(response.body)["project_archives"]
    assert_equal [ range.id ], corps["archives"].map { _1["id"] }
    assert_equal [ @project.id ], corps["corbeille"].map { _1["id"] }
    assert_equal "Verger expérimental", corps["corbeille"].first["name"]
  end

  test "un membre ne voit pas la section corbeille des archives" do
    @project.trash!
    sign_in_as @membre
    post switch_hub_path(@hub)

    get "/api/v1/my/project_archives"
    assert_response :success
    assert_empty JSON.parse(response.body)["project_archives"]["corbeille"]
    assert_no_match "Verger expérimental", response.body
  end
end
