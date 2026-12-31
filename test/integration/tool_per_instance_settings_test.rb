require "test_helper"

# #825 — les réglages PAR INSTANCE d'outil. Terranova permet depuis toujours
# d'installer deux Calendriers ou deux Chats dans un projet, mais les deux se
# comportaient exactement pareil. Basecamp en a deux qui comptent : un second
# Chat n'inclut pas tout le monde d'office, et un second Calendrier se règle
# « événements seuls ».
class ToolPerInstanceSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    # Les fixtures d'utilisateurs n'ont pas de nom ; une @mention se cherche par
    # le nom — sans lui, le test de la mention mesurerait le vide.
    @user.update!(full_name: "Michael Brasseur") if @user.composed_name.blank?
    @member.update!(full_name: "Maïlys Vanloo") if @member.composed_name.blank?
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger de Purnode", kind: "circle", creator: @user)
    [ @user, @member ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
  end

  # ── Le socle ───────────────────────────────────────────────────────────────

  test "une instance neuve n'a aucun réglage écrit, et se comporte comme avant" do
    tool = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)
    assert_equal({}, tool.settings)
    assert tool.show_dated_todos?, "le défaut est le comportement d'avant"
  end

  test "seules les clés déclarées pour ce type sont acceptées" do
    calendar = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)

    # `auto_subscribe` n'existe pas pour un calendrier : un POST forgé ne l'écrit pas.
    patch project_tool_path(@project, calendar),
          params: { tool: { settings: { auto_subscribe: "0", show_dated_todos: "0" } } }
    calendar.reload
    assert_equal({ "show_dated_todos" => false }, calendar.settings)
  end

  test "les réglages d'une instance sont réservés aux membres du projet" do
    calendar = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)
    @project.update!(access: "invite_only")
    outside = User.create!(email_address: "dehors-825@terranova.test", full_name: "Dana Dehors",
                          kind: "human", password: "password")
    Membership.find_or_create_by!(user: outside, hub: @hub) { |m| m.role = "member" }

    sign_in_as outside
    post switch_hub_path(@hub)
    patch project_tool_path(@project, calendar), params: { tool: { settings: { show_dated_todos: "0" } } }
    assert_response :forbidden
    assert calendar.reload.show_dated_todos?
  end

  # ── Calendrier : « Afficher les tâches datées » ────────────────────────────

  test "le flux iCal d'un calendrier coupé n'emporte pas les tâches datées" do
    open = @project.install_tool!(kind: "schedule", name: "Agenda du chantier", creator: @user)
    closed  = @project.install_tool!(kind: "schedule", name: "Agenda des visites", creator: @user)
    task = compose_todo("Commander les greffons", Date.new(2026, 7, 15))
    closed.update!(settings: { "show_dated_todos" => false })

    token = @user.signed_id(purpose: :calendar_feed)

    get ical_schedule_path(open.root_recording, show: "events_tasks", token: token)
    assert_response :success
    assert_match task.title, response.body

    # L'URL du flux est devinable : le réglage doit tenir CONTRE le paramètre,
    # sinon il se contourne en éditant une adresse.
    get ical_schedule_path(closed.root_recording, show: "events_tasks", token: token)
    assert_response :success
    assert_no_match task.title, response.body
  end

  # ── Chat : « Abonner les membres du projet » ───────────────────────────────

  test "le premier Chat abonne tout le monde, le second personne" do
    first = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second  = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)

    assert first.auto_subscribe?
    assert_not second.auto_subscribe?, "un second salon n'inclut pas tout le monde (parité Basecamp)"

    assert first.root_recording.subscribed?(@member)
    assert_not second.root_recording.subscribed?(@member)
  end

  test "arriver dans le projet n'abonne qu'aux salons à abonnement automatique" do
    first = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second  = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    new = User.create!(email_address: "nouveau-825@terranova.test", full_name: "Nadia Nouvelle",
                           kind: "human", password: "password")
    Membership.find_or_create_by!(user: new, hub: @hub) { |m| m.role = "member" }

    @project.project_memberships.create!(user: new)
    assert first.root_recording.reload.subscribed?(new)
    assert_not second.root_recording.reload.subscribed?(new)
  end

  test "un salon sans abonnement automatique ne réveille pas le projet" do
    first = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second  = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    [ first, second ].each { |o| o.root_recording.recordable.update_column(:last_activity_at, 7.hours.ago) }

    # Le premier salon réveille : le membre est prévenu bien qu'il n'ait rien fait.
    assert_difference -> { chats(@member).count }, 1 do
      first.root_recording.recordable.lines.create!(creator: @user, body: "On reprend lundi ?")
    end

    # Le second, non : personne n'y est abonné, et le réveil n'y supplée pas.
    assert_no_difference -> { chats(@member).count } do
      second.root_recording.recordable.lines.create!(creator: @user, body: "Bétonnière livrée.")
    end
  end

  test "dans un salon sans abonnement automatique, la cloche et la mention parlent encore" do
    @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    assert_not second.auto_subscribe?
    channel = second.root_recording

    # La mention atteint qui n'est pas abonné.
    assert_difference -> { Notification.where(recipient: @member, kind: "mention").count }, 1 do
      channel.recordable.lines.create!(creator: @user, body: "@#{@member.composed_name} tu passes ?")
    end

    # La cloche aussi : abonné à la main, le membre reçoit l'ambiant.
    channel.subscribe!(@member)
    channel.recordable.update_column(:last_activity_at, 1.minute.ago)
    assert_difference -> { chats(@member).count }, 1 do
      channel.recordable.lines.create!(creator: @user, body: "Le sable est arrivé.")
    end
  end

  test "le réglage d'un salon se coupe après coup, et l'écran le propose" do
    first = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)

    # La page v1 (`?ancienne=1`) : l'écran React lit les mêmes cases dans les réglages du projet (voir plus bas).
    get edit_project_tool_path(@project, first, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=tool-settings-fieldset]", 1
    assert_select "[data-testid=tool-setting-auto-subscribe]", 1

    patch project_tool_path(@project, first), params: { tool: { settings: { auto_subscribe: "0" } } }
    assert_not first.reload.auto_subscribe?
  end

  # v2 : le Chat et le Calendrier n'ont pas d'onglet, mais leurs réglages d'instance vivent dans l'écran React
  # « Réglages de l'outil » ; la page v1 y mène, et les réglages du projet les portent (avec leurs cases).
  test "le Chat et le Calendrier : la page v1 des réglages mène à l'écran React, qui lit leurs cases" do
    channel = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user)

    [ channel, agenda ].each do |tool|
      get edit_project_tool_path(@project, tool)
      assert_redirected_to "/app/projects/#{@project.id}/settings/tools/#{tool.id}"
    end

    json = ProjectSettings.new(@user, @project).as_json
    assert_not json[:outils].any? { |o| o[:id].in?([ channel.id, agenda.id ]) }, "ils ne sont pas des onglets"
    outside = json[:outils_hors_onglets].index_by { |o| o[:id] }
    assert_equal %w[auto_subscribe], outside.fetch(channel.id)[:reglages].map { |r| r[:cle] }
    assert_equal %w[show_dated_todos], outside.fetch(agenda.id)[:reglages].map { |r| r[:cle] }
    assert_equal true, outside.fetch(channel.id)[:reglages].first[:actif]
  end

  test "la page v1 des réglages d'un outil reste servie sur ?ancienne=1 et dans un cadre Turbo" do
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user)

    get edit_project_tool_path(@project, agenda, ancienne: 1)
    assert_response :success
    get edit_project_tool_path(@project, agenda), headers: { "Turbo-Frame" => "modal" }
    assert_response :success
  end

  test "un outil d'un autre projet ou d'un autre hub reste un 404, jamais une redirection" do
    other_hub = hubs(:catalunya)
    elsewhere = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    tool = elsewhere.install_tool!(kind: "schedule", creator: @user)
    get edit_project_tool_path(elsewhere, tool)
    assert_response :not_found

    other = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @user)
    other.project_memberships.find_or_create_by!(user: @user)
    get edit_project_tool_path(@project, tool)
    assert_response :not_found
  end

  test "un outil des onglets sans réglage : son écran est celui de React, sans section vide" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user)
    get edit_project_tool_path(@project, board)
    assert_redirected_to "/app/projects/#{@project.id}/settings/tools/#{board.id}"
    assert_empty ProjectSettings.new(@user, @project).as_json[:outils].find { _1[:id] == board.id }[:reglages]
  end

  # ── L'API dit ce que l'écran dit ───────────────────────────────────────────

  test "l'API expose les réglages d'une instance" do
    @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    token = ApiToken.create!(user: @user, hub: @hub, name: "test-825", scopes: %w[projecto])

    get "/api/v1/projects/#{@project.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    tools = response.parsed_body.fetch("project").fetch("tools")
    render = tools.find { |o| o["id"] == second.id }
    assert_equal({ "auto_subscribe" => false }, render.fetch("settings"))
  end

  private

  def chats(user) = Notification.where(recipient: user, kind: "chat")

  # Le premier todoset du projet est créé à la demande — la tâche datée doit
  # vivre dans le projet pour que les calendriers puissent la voir (ou non).
  def compose_todo(title, due_on)
    @todoset ||= @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list ||= Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                  recordable: Todolist.new, title: "Chantier")
    Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                       recordable: Todo.new(due_on: due_on), title: title)
  end
end
