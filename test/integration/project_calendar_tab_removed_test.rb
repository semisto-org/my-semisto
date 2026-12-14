require "test_helper"

# Michael, 2026-10-29 : « retirer l'affichage de l'outil Calendrier au sein des
# projets, pour tout concentrer sur le calendrier global ». On garde le lien
# entre événements et projets, et les événements dans la vue « Activité ».
#
# L'outil reste installé (`Tool::OFF_TAB_KINDS`) : il porte les événements et
# fait entrer le projet au calendrier du hub. Seuls ses écrans disparaissent.
class ProjectCalendarTabRemovedTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger du bas", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @calendar = @project.install_tool!(kind: "schedule", creator: @user)
    @board = @project.install_tool!(kind: "message_board", creator: @user)
  end

  test "le projet n'a plus d'onglet Calendrier, les autres outils gardent le leur" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-tab-#{@calendar.id}]", 0
    assert_select "[data-tool-kind=schedule]", 0
    assert_select "[data-testid=project-tab-#{@board.id}]", 1
  end

  test "les réglages du projet ne listent plus le Calendrier, ni ne le proposent à l'ajout" do
    get edit_project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=tab-enabled-#{@calendar.id}]", 0
    assert_select "[data-testid=tab-enabled-#{@board.id}]", 1
    assert_select "[data-testid=add-tool-form] select option[value=schedule]", 0
  end

  test "l'adresse de l'ancien calendrier de projet mène au calendrier du hub, filtré sur le projet" do
    # La v1 gardée (`?ancienne=1`) : le calendrier du hub v1, filtré sur le projet.
    get schedule_path(@calendar.root_recording, ancienne: 1)
    assert_redirected_to calendar_path(project_ids: [ @project.id ], ancienne: 1)

    get schedule_path(@calendar.root_recording, start: "2026-07-14", ancienne: 1)
    assert_redirected_to calendar_path(project_ids: [ @project.id ], month: "2026-07", ancienne: 1)
  end

  test "sans `ancienne`, elle mène à l'Agenda React, filtré sur le projet et au mois visé" do
    get schedule_path(@calendar.root_recording)
    assert_redirected_to "/app/agenda?projets=#{@project.id}&vue=mois"

    get schedule_path(@calendar.root_recording, start: "2026-07-14")
    assert_redirected_to "/app/agenda?date=2026-07-01&projets=#{@project.id}&vue=mois"
  end

  test "l'événement reste lié au projet : au calendrier du hub et dans l'Activité du projet" do
    post schedule_schedule_entries_path(@calendar.root_recording),
         params: { schedule_entry: { title: "Taille estivale", starts_at: "2026-07-14T10:00", all_day: "0" } }
    assert_equal @project, Recording.find_by!(title: "Taille estivale").bucket

    get calendar_path(project_ids: [ @project.id ], month: "2026-07", view: "calendar", ancienne: 1)
    assert_response :success
    assert_includes response.body, "Taille estivale"

    # Le fil de l'Activité du projet se charge dans son cadre paresseux.
    get feed_project_activity_path(@project)
    assert_response :success
    assert_includes response.body, "Taille estivale"
  end

  test "un projet créé à l'écran reçoit toujours son calendrier, sans case à cocher" do
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    formulaire = JSON.parse(response.body)["new_project"]
    assert_not_includes formulaire["outils"].map { _1["kind"] }, "schedule" # pas une case à cocher
    assert_includes formulaire["outils_toujours"], "schedule" # mais envoyé avec le formulaire

    post projects_path, params: { project: { name: "Haie champêtre", kind: "circle" },
                                  tools: %w[message_board schedule] }
    cree = Project.find_by!(name: "Haie champêtre")
    assert cree.tools.exists?(kind: "schedule")
    assert_includes Project.with_calendar, cree, "le projet doit entrer au calendrier du hub"
  end

  test "la carte d'un projet ne montre plus l'icône du Calendrier" do
    get root_path(ancienne: 1)
    assert_response :success
    titres = css_select("[data-testid=card-tool-icon]").map { |n| n["title"] }
    assert_not_includes titres, @calendar.name.presence || "schedule"
  end
end
