require "test_helper"

# Les liens profonds mènent à l'écran React quand il existe (`LinkV2`), par les
# trois portes : la porte /ouvrir (Recherche, notifications, « Pour toi », La
# totale), les liens `app:` des API, et les e-mails (`everything_item_url`).
# Chaque type de la table est balayé ; un type sans écran React garde sa v1.
class DeepLinksTest < ActionDispatch::IntegrationTest
  # Un « contexte de vue » minimal : les routes + `EverythingHelper`, avec un hôte,
  # comme un mailer.
  class MailView
    include Rails.application.routes.url_helpers
    include EverythingHelper
    def default_url_options = { host: "example.org" }
  end

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @me
    @elements = {}
    Current.set(user: @me, hub: @hub) do
      @project = Project.create!(hub: @hub, name: "Verger des liens", kind: "circle", creator: @me)
      @project.project_memberships.create!(user: @me)
      root = ->(kind) { @project.install_tool!(kind: kind, creator: @me).root_recording }
      composer = ->(parent, recordable, title) { Recording.compose!(bucket: @project, creator: @me, parent: parent, recordable: recordable, title: title) }

      @elements["MessageBoard"] = root.("message_board")
      @elements["Message"] = composer.(@elements["MessageBoard"], Message.new, "Annonce")
      @elements["Vault"] = root.("vault")
      @elements["Document"] = Document.post!(@elements["Vault"], creator: @me, title: "Charte", body: "Texte")
      @elements["Todoset"] = root.("todoset")
      @elements["Todolist"] = composer.(@elements["Todoset"], Todolist.new, "Chantier")
      @elements["Todo"] = composer.(@elements["Todolist"], Todo.new, "Planter")
      @elements["HillChartSnapshot"] = composer.(@elements["Todoset"], HillChartSnapshot.new(positions: {}), "État de la colline")
      @elements["ScheduleEntry"] = composer.(root.("schedule"), ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9)), "Chantier collectif")
      @elements["RetrospectiveBoard"] = root.("retrospective")
      @elements["Retrospective"] = Retrospective.start!(@elements["RetrospectiveBoard"], creator: @me, title: "Rétro", kind: "end_of_project")
      @elements["CardTable"] = root.("card_table")
      @elements["CardColumn"] = @elements["CardTable"].children.first
      @elements["Card"] = composer.(@elements["CardColumn"], Card.new, "Poser les piquets")
      @elements["Questionnaire"] = root.("questionnaire")
      @elements["Question"] = composer.(@elements["Questionnaire"], Question.new(frequency: "weekly"), "Ça va ?")
    end
  end

  test "la porte /ouvrir mène chaque type de la table à son écran React" do
    @elements.each do |type, recording|
      assert LinkV2::PATHS.key?(type), "#{type} : le banc ne balaie que des types de la table"
      get "/open/recording/#{recording.id}"
      assert_redirected_to LinkV2.app_url_path(recording), type
      assert_equal @hub.id, session[:hub_id], type
    end
  end

  test "les chemins React de la porte, un par un" do
    p = @project.id
    expected = {
      "Message" => "/app/projects/#{p}/messages/#{@elements['Message'].id}",
      "MessageBoard" => "/app/projects/#{p}/messages?board=#{@elements['MessageBoard'].id}",
      "Document" => "/app/projects/#{p}/documents/document/#{@elements['Document'].id}",
      "Vault" => "/app/projects/#{p}/documents/#{@elements['Vault'].id}",
      "Todo" => "/app/projects/#{p}/todos/#{@elements['Todo'].id}",
      "Todolist" => "/app/projects/#{p}/todolists/#{@elements['Todolist'].id}",
      "Todoset" => "/app/projects/#{p}/tasks",
      "HillChartSnapshot" => "/app/projects/#{p}/tasks/hill-chart/snapshots/#{@elements['HillChartSnapshot'].id}",
      "ScheduleEntry" => "/app/events/#{@elements['ScheduleEntry'].id}",
      "Retrospective" => "/app/projects/#{p}/retrospectives/#{@elements['Retrospective'].id}?board=#{@elements['RetrospectiveBoard'].id}",
      "RetrospectiveBoard" => "/app/projects/#{p}/retrospectives?board=#{@elements['RetrospectiveBoard'].id}",
      "CardTable" => "/app/projects/#{p}/card-tables/#{@elements['CardTable'].id}",
      "CardColumn" => "/app/projects/#{p}/columns/#{@elements['CardColumn'].id}",
      "Card" => "/app/projects/#{p}/cards/#{@elements['Card'].id}",
      "Questionnaire" => "/app/projects/#{p}",
      "Question" => "/app/projects/#{p}"
    }
    expected.each do |type, path|
      get "/open/recording/#{@elements[type].id}"
      assert_redirected_to path, type
    end
  end

  test "une notification mène à l'écran React de ce dont elle parle, et se marque lue" do
    message = @elements["Message"]
    mention = Notification.create!(recipient: @me, actor: @other_one, recording: message, kind: "mention", hub: @hub)
    get "/open/notification/#{mention.id}"
    assert_redirected_to "/app/projects/#{@project.id}/messages/#{message.id}"
    assert mention.reload.read_at
  end

  test "un calendrier de projet n'a pas d'écran à lui : la porte mène à son adresse, qui ouvre l'Agenda filtré sur le projet" do
    agenda = @project.tools.find_by!(kind: "schedule").root_recording
    get "/open/recording/#{agenda.id}"
    assert_redirected_to "/schedules/#{agenda.id}"
    follow_redirect!
    assert_redirected_to "/app/agenda?projects=#{@project.id}"
  end

  test "le chat d'un projet mène à son canal de la Messagerie" do
    channel = Current.set(user: @me, hub: @hub) { @project.install_tool!(kind: "campfire", creator: @me).root_recording }
    get "/open/recording/#{channel.id}"
    assert_redirected_to "/app/messaging/channel/#{channel.id}"
  end

  test "les e-mails mènent à l'écran React, en URL absolue ; sans écran React, à la v1" do
    view = MailView.new
    message = @elements["Message"]
    assert_equal "http://example.org/app/projects/#{@project.id}/messages/#{message.id}", view.everything_item_url(message)
    todo = @elements["Todo"]
    assert_equal "http://example.org/app/projects/#{@project.id}/todos/#{todo.id}", view.everything_item_url(todo)

    agenda = @project.tools.find_by!(kind: "schedule").root_recording
    assert_equal "http://example.org/schedules/#{agenda.id}", view.everything_item_url(agenda)
  end

  test "chaque type de la table donne un lien d'e-mail absolu vers /app" do
    view = MailView.new
    @elements.each do |type, recording|
      url = view.everything_item_url(recording)
      assert url.start_with?("http://example.org/app/"), "#{type} : #{url}"
    end
  end

  test "l'adresse v1 d'une mise à jour du Hill Chart mène à sa page React ; v1 gardée si l'outil Tâches est éteint" do
    post switch_hub_path(@hub)
    snapshot = @elements["HillChartSnapshot"]
    get hill_chart_snapshot_path(snapshot)
    assert_redirected_to "/app/projects/#{@project.id}/tasks/hill-chart/snapshots/#{snapshot.id}"

    Current.set(user: @me, hub: @hub) { @project.tools.find_by(kind: "todoset").update!(enabled: false) }
    get hill_chart_snapshot_path(snapshot)
    assert_response :success
  end

  test "les adresses v1 d'un check-in mènent au projet en React" do
    post switch_hub_path(@hub)
    get questionnaire_path(@elements["Questionnaire"])
    assert_redirected_to "/app/projects/#{@project.id}"
    get question_path(@elements["Question"])
    assert_redirected_to "/app/projects/#{@project.id}"
  end

  # Un second tableau de rétrospective : `Retrospectives` ne lit que `?board=`
  # ou le premier tableau, le lien doit donc nommer le sien.
  test "deux tableaux de rétrospective : la rétro, son post-it et le tableau s'ouvrent sur LE bon" do
    second = Current.set(user: @me, hub: @hub) { @project.install_tool!(kind: "retrospective", name: "Rétros bis", creator: @me).root_recording }
    retro2, note = Current.set(user: @me, hub: @hub) do
      r = Retrospective.start!(second, creator: @me, title: "Rétro bis", kind: "end_of_project")
      [ r, Recording.compose!(bucket: @project, creator: @me, parent: r, recordable: RetroNote.new(kind: "keep"), title: "Garder le paillage") ]
    end
    base = "/app/projects/#{@project.id}/retrospectives"
    get "/open/recording/#{retro2.id}"
    assert_redirected_to "#{base}/#{retro2.id}?board=#{second.id}"
    get "/open/recording/#{retro2.id}?step=kiss"
    assert_redirected_to "#{base}/#{retro2.id}?board=#{second.id}&step=kiss"
    get "/open/recording/#{note.id}"
    assert_redirected_to "#{base}/#{retro2.id}?board=#{second.id}&step=kiss"
    get "/open/recording/#{second.id}"
    assert_redirected_to "#{base}?board=#{second.id}"
    get "/open/recording/#{@elements['Retrospective'].id}"
    assert_redirected_to "#{base}/#{@elements['Retrospective'].id}?board=#{@elements['RetrospectiveBoard'].id}"
  end

  test "deux tableaux de messages : le lien nomme le tableau, le message le retrouve seul" do
    second = Current.set(user: @me, hub: @hub) { @project.install_tool!(kind: "message_board", name: "Annonces", creator: @me).root_recording }
    get "/open/recording/#{second.id}"
    assert_redirected_to "/app/projects/#{@project.id}/messages?board=#{second.id}"
  end

  # Les pages React ne lisent que `ProjectTasks#todoset` : le premier outil
  # Tâches activé. Un second todoset, ou un outil éteint, garde sa page v1.
  test "un second todoset : ses tâches gardent le lien v1, celles du todoset lisible vont en React" do
    second = Current.set(user: @me, hub: @hub) { @project.install_tool!(kind: "todoset", name: "Tâches bis", creator: @me).root_recording }
    list2, task2 = Current.set(user: @me, hub: @hub) do
      l = Recording.compose!(bucket: @project, creator: @me, parent: second, recordable: Todolist.new, title: "Bis")
      [ l, Recording.compose!(bucket: @project, creator: @me, parent: l, recordable: Todo.new, title: "Tâche bis") ]
    end
    assert_equal @elements["Todoset"].id, ProjectTasks.new(nil, @project).todoset.id
    snapshot2 = Current.set(user: @me, hub: @hub) { Recording.compose!(bucket: @project, creator: @me, parent: second, recordable: HillChartSnapshot.new(positions: {}), title: "Bis") }
    [ second, list2, task2, snapshot2 ].each { |r| assert_nil LinkV2.app_path(r), r.recordable_type }
    [ "Todoset", "Todolist", "Todo", "HillChartSnapshot" ].each { |t| assert LinkV2.app_path(@elements[t]), t }
    get "/open/recording/#{task2.id}"
    assert_redirected_to @controller.view_context.my_task_open_path(task2)
  end

  test "l'outil Tâches éteint : plus de page React pour ses tâches, le lien v1 est gardé" do
    Current.set(user: @me, hub: @hub) { @project.tools.find_by(kind: "todoset").update!(enabled: false) }
    Current.reset
    %w[Todoset Todolist Todo HillChartSnapshot].each { |t| assert_nil LinkV2.app_path(@elements[t]), t }
  end

  test "un outil éteint ou masqué par le hub : messages, documents, cartes, boîtes gardent le lien v1" do
    inbox = Current.set(user: @me, hub: @hub) { @project.install_tool!(kind: "inbox", creator: @me).root_recording }
    assert LinkV2.app_path(@elements["Message"]) && LinkV2.app_path(inbox)
    Current.set(user: @me, hub: @hub) do
      %w[message_board vault card_table inbox].each { |k| @project.tools.find_by(kind: k).update!(enabled: false) }
    end
    Current.reset
    %w[Message MessageBoard Document Vault CardTable CardColumn Card].each { |t| assert_nil LinkV2.app_path(@elements[t]), t }
    assert_nil LinkV2.app_path(inbox)
    assert LinkV2.app_path(@elements["ScheduleEntry"])
    assert_equal message_path(@elements["Message"]), MailView.new.everything_item_path(@elements["Message"])
  end

  test "le contexte d'un projet est calculé une fois par requête, pas une fois par ligne" do
    Current.reset
    LinkV2.app_path(@elements["Todo"])
    sql = []
    counter = ->(*, payload) { sql << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      %w[Todolist Todoset Message Document CardTable].each { |t| LinkV2.app_path(@elements[t]) }
    end
    # Le contexte est déjà là : plus aucune requête sur les outils, malgré cinq lignes.
    assert_empty sql.grep(/FROM "tools"/)
    assert_equal 1, Current.v2_links.size
  end

  test "l'ancienne vue d'ensemble Administratif v1 mène à l'accueil React, structure et exercice gardés" do
    InterfaceGrant.create!(user: @me, interface: "administratio", hub: @hub)
    post switch_hub_path(@hub)
    get administratio_overview_path
    assert_redirected_to "/app/administration"
    get administratio_overview_path(structure_id: 3, exercice: 2026, period: "2026-T4")
    assert_redirected_to "/app/administration?fiscal_year=2026&period=2026-T4&structure_id=3"
  end
end
