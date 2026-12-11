require "test_helper"

# #825 — les réglages PAR INSTANCE d'outil. Terranova permet depuis toujours
# d'installer deux Calendriers ou deux Chats dans un projet, mais les deux se
# comportaient exactement pareil. Basecamp en a deux qui comptent : un second
# Chat n'inclut pas tout le monde d'office, et un second Calendrier se règle
# « événements seuls ».
class ToolPerInstanceSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    # Les fixtures d'utilisateurs n'ont pas de nom ; une @mention se cherche par
    # le nom — sans lui, le test de la mention mesurerait le vide.
    @user.update!(full_name: "Michael Brasseur") if @user.composed_name.blank?
    @membre.update!(full_name: "Maïlys Vanloo") if @membre.composed_name.blank?
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger de Purnode", kind: "circle", creator: @user)
    [ @user, @membre ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
  end

  # ── Le socle ───────────────────────────────────────────────────────────────

  test "une instance neuve n'a aucun réglage écrit, et se comporte comme avant" do
    outil = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)
    assert_equal({}, outil.settings)
    assert outil.show_dated_todos?, "le défaut est le comportement d'avant"
  end

  test "seules les clés déclarées pour ce type sont acceptées" do
    calendrier = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)

    # `auto_subscribe` n'existe pas pour un calendrier : un POST forgé ne l'écrit pas.
    patch project_tool_path(@project, calendrier),
          params: { tool: { settings: { auto_subscribe: "0", show_dated_todos: "0" } } }
    calendrier.reload
    assert_equal({ "show_dated_todos" => false }, calendrier.settings)
  end

  test "les réglages d'une instance sont réservés aux membres du projet" do
    calendrier = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)
    @project.update!(access: "invite_only")
    dehors = User.create!(email_address: "dehors-825@terranova.test", full_name: "Dana Dehors",
                          kind: "human", password: "password")
    Membership.find_or_create_by!(user: dehors, hub: @hub) { |m| m.role = "member" }

    sign_in_as dehors
    post switch_hub_path(@hub)
    patch project_tool_path(@project, calendrier), params: { tool: { settings: { show_dated_todos: "0" } } }
    assert_response :forbidden
    assert calendrier.reload.show_dated_todos?
  end

  # ── Calendrier : « Afficher les tâches datées » ────────────────────────────

  test "le flux iCal d'un calendrier coupé n'emporte pas les tâches datées" do
    ouvert = @project.install_tool!(kind: "schedule", name: "Agenda du chantier", creator: @user)
    ferme  = @project.install_tool!(kind: "schedule", name: "Agenda des visites", creator: @user)
    tache = compose_todo("Commander les greffons", Date.new(2026, 7, 15))
    ferme.update!(settings: { "show_dated_todos" => false })

    jeton = @user.signed_id(purpose: :calendar_feed)

    get ical_schedule_path(ouvert.root_recording, show: "events_tasks", token: jeton)
    assert_response :success
    assert_match tache.title, response.body

    # L'URL du flux est devinable : le réglage doit tenir CONTRE le paramètre,
    # sinon il se contourne en éditant une adresse.
    get ical_schedule_path(ferme.root_recording, show: "events_tasks", token: jeton)
    assert_response :success
    assert_no_match tache.title, response.body
  end

  # ── Chat : « Abonner les membres du projet » ───────────────────────────────

  test "le premier Chat abonne tout le monde, le second personne" do
    premier = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second  = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)

    assert premier.auto_subscribe?
    assert_not second.auto_subscribe?, "un second salon n'inclut pas tout le monde (parité Basecamp)"

    assert premier.root_recording.subscribed?(@membre)
    assert_not second.root_recording.subscribed?(@membre)
  end

  test "arriver dans le projet n'abonne qu'aux salons à abonnement automatique" do
    premier = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second  = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    nouveau = User.create!(email_address: "nouveau-825@terranova.test", full_name: "Nadia Nouvelle",
                           kind: "human", password: "password")
    Membership.find_or_create_by!(user: nouveau, hub: @hub) { |m| m.role = "member" }

    @project.project_memberships.create!(user: nouveau)
    assert premier.root_recording.reload.subscribed?(nouveau)
    assert_not second.root_recording.reload.subscribed?(nouveau)
  end

  test "un salon sans abonnement automatique ne réveille pas le projet" do
    premier = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second  = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    [ premier, second ].each { |o| o.root_recording.recordable.update_column(:last_activity_at, 7.hours.ago) }

    # Le premier salon réveille : le membre est prévenu bien qu'il n'ait rien fait.
    assert_difference -> { chats(@membre).count }, 1 do
      premier.root_recording.recordable.lines.create!(creator: @user, body: "On reprend lundi ?")
    end

    # Le second, non : personne n'y est abonné, et le réveil n'y supplée pas.
    assert_no_difference -> { chats(@membre).count } do
      second.root_recording.recordable.lines.create!(creator: @user, body: "Bétonnière livrée.")
    end
  end

  test "dans un salon sans abonnement automatique, la cloche et la mention parlent encore" do
    @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    assert_not second.auto_subscribe?
    salon = second.root_recording

    # La mention atteint qui n'est pas abonné.
    assert_difference -> { Notification.where(recipient: @membre, kind: "mention").count }, 1 do
      salon.recordable.lines.create!(creator: @user, body: "@#{@membre.composed_name} tu passes ?")
    end

    # La cloche aussi : abonné à la main, le membre reçoit l'ambiant.
    salon.subscribe!(@membre)
    salon.recordable.update_column(:last_activity_at, 1.minute.ago)
    assert_difference -> { chats(@membre).count }, 1 do
      salon.recordable.lines.create!(creator: @user, body: "Le sable est arrivé.")
    end
  end

  test "le réglage d'un salon se coupe après coup, et l'écran le propose" do
    premier = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)

    # La page v1 (`?ancienne=1`) : l'écran React lit les mêmes cases dans les réglages du projet (voir plus bas).
    get edit_project_tool_path(@project, premier, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=tool-settings-fieldset]", 1
    assert_select "[data-testid=tool-setting-auto-subscribe]", 1

    patch project_tool_path(@project, premier), params: { tool: { settings: { auto_subscribe: "0" } } }
    assert_not premier.reload.auto_subscribe?
  end

  # v2 : le Chat et le Calendrier n'ont pas d'onglet, mais leurs réglages d'instance vivent dans l'écran React
  # « Réglages de l'outil » ; la page v1 y mène, et les réglages du projet les portent (avec leurs cases).
  test "le Chat et le Calendrier : la page v1 des réglages mène à l'écran React, qui lit leurs cases" do
    salon = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user)

    [ salon, agenda ].each do |outil|
      get edit_project_tool_path(@project, outil)
      assert_redirected_to "/app/projets/#{@project.id}/reglages/outils/#{outil.id}"
    end

    json = ReglagesDuProjet.new(@user, @project).as_json
    assert_not json[:outils].any? { |o| o[:id].in?([ salon.id, agenda.id ]) }, "ils ne sont pas des onglets"
    hors = json[:outils_hors_onglets].index_by { |o| o[:id] }
    assert_equal %w[auto_subscribe], hors.fetch(salon.id)[:reglages].map { |r| r[:cle] }
    assert_equal %w[show_dated_todos], hors.fetch(agenda.id)[:reglages].map { |r| r[:cle] }
    assert_equal true, hors.fetch(salon.id)[:reglages].first[:actif]
  end

  test "la page v1 des réglages d'un outil reste servie sur ?ancienne=1 et dans un cadre Turbo" do
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user)

    get edit_project_tool_path(@project, agenda, ancienne: 1)
    assert_response :success
    get edit_project_tool_path(@project, agenda), headers: { "Turbo-Frame" => "modal" }
    assert_response :success
  end

  test "un outil d'un autre projet ou d'un autre hub reste un 404, jamais une redirection" do
    autre_hub = hubs(:catalunya)
    ailleurs = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "circle", creator: @user)
    outil = ailleurs.install_tool!(kind: "schedule", creator: @user)
    get edit_project_tool_path(ailleurs, outil)
    assert_response :not_found

    autre = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @user)
    autre.project_memberships.find_or_create_by!(user: @user)
    get edit_project_tool_path(@project, outil)
    assert_response :not_found
  end

  test "un outil des onglets sans réglage : son écran est celui de React, sans section vide" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user)
    get edit_project_tool_path(@project, board)
    assert_redirected_to "/app/projets/#{@project.id}/reglages/outils/#{board.id}"
    assert_empty ReglagesDuProjet.new(@user, @project).as_json[:outils].find { _1[:id] == board.id }[:reglages]
  end

  # ── L'API dit ce que l'écran dit ───────────────────────────────────────────

  test "l'API expose les réglages d'une instance" do
    @project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    second = @project.install_tool!(kind: "campfire", name: "Chantier", creator: @user)
    jeton = ApiToken.create!(user: @user, hub: @hub, name: "test-825", scopes: %w[projecto])

    get "/api/v1/projects/#{@project.id}", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :success
    outils = response.parsed_body.fetch("project").fetch("tools")
    rendu = outils.find { |o| o["id"] == second.id }
    assert_equal({ "auto_subscribe" => false }, rendu.fetch("settings"))
  end

  private

  def chats(user) = Notification.where(recipient: user, kind: "chat")

  # Le premier todoset du projet est créé à la demande — la tâche datée doit
  # vivre dans le projet pour que les calendriers puissent la voir (ou non).
  def compose_todo(title, due_on)
    @todoset ||= @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @liste ||= Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                  recordable: Todolist.new, title: "Chantier")
    Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                       recordable: Todo.new(due_on: due_on), title: title)
  end
end
