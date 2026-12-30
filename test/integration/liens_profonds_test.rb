require "test_helper"

# Les liens profonds mènent à l'écran React quand il existe (`LienV2`), par les
# trois portes : la porte /ouvrir (Recherche, notifications, « Pour toi », La
# totale), les liens `app:` des API, et les e-mails (`everything_item_url`).
# Chaque type de la table est balayé ; un type sans écran React garde sa v1.
class LiensProfondsTest < ActionDispatch::IntegrationTest
  # Un « contexte de vue » minimal : les routes + `EverythingHelper`, avec un hôte,
  # comme un mailer.
  class VueMail
    include Rails.application.routes.url_helpers
    include EverythingHelper
    def default_url_options = { host: "example.org" }
  end

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @moi
    @elements = {}
    Current.set(user: @moi, hub: @hub) do
      @projet = Project.create!(hub: @hub, name: "Verger des liens", kind: "circle", creator: @moi)
      @projet.project_memberships.create!(user: @moi)
      racine = ->(kind) { @projet.install_tool!(kind: kind, creator: @moi).root_recording }
      composer = ->(parent, recordable, titre) { Recording.compose!(bucket: @projet, creator: @moi, parent: parent, recordable: recordable, title: titre) }

      @elements["MessageBoard"] = racine.("message_board")
      @elements["Message"] = composer.(@elements["MessageBoard"], Message.new, "Annonce")
      @elements["Vault"] = racine.("vault")
      @elements["Document"] = Document.post!(@elements["Vault"], creator: @moi, title: "Charte", body: "Texte")
      @elements["Todoset"] = racine.("todoset")
      @elements["Todolist"] = composer.(@elements["Todoset"], Todolist.new, "Chantier")
      @elements["Todo"] = composer.(@elements["Todolist"], Todo.new, "Planter")
      @elements["HillChartSnapshot"] = composer.(@elements["Todoset"], HillChartSnapshot.new(positions: {}), "État de la colline")
      @elements["ScheduleEntry"] = composer.(racine.("schedule"), ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9)), "Chantier collectif")
      @elements["RetrospectiveBoard"] = racine.("retrospective")
      @elements["Retrospective"] = Retrospective.start!(@elements["RetrospectiveBoard"], creator: @moi, title: "Rétro", kind: "end_of_project")
      @elements["CardTable"] = racine.("card_table")
      @elements["CardColumn"] = @elements["CardTable"].children.first
      @elements["Card"] = composer.(@elements["CardColumn"], Card.new, "Poser les piquets")
      @elements["Questionnaire"] = racine.("questionnaire")
      @elements["Question"] = composer.(@elements["Questionnaire"], Question.new(frequency: "weekly"), "Ça va ?")
    end
  end

  test "la porte /ouvrir mène chaque type de la table à son écran React" do
    @elements.each do |type, recording|
      assert LienV2::CHEMINS.key?(type), "#{type} : le banc ne balaie que des types de la table"
      get "/ouvrir/recording/#{recording.id}"
      assert_redirected_to LienV2.app_url_path(recording), type
      assert_equal @hub.id, session[:hub_id], type
    end
  end

  test "les chemins React de la porte, un par un" do
    p = @projet.id
    attendus = {
      "Message" => "/app/projects/#{p}/messages/#{@elements['Message'].id}",
      "MessageBoard" => "/app/projects/#{p}/messages?tableau=#{@elements['MessageBoard'].id}",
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
    attendus.each do |type, chemin|
      get "/ouvrir/recording/#{@elements[type].id}"
      assert_redirected_to chemin, type
    end
  end

  test "une notification mène à l'écran React de ce dont elle parle, et se marque lue" do
    message = @elements["Message"]
    mention = Notification.create!(recipient: @moi, actor: @autre, recording: message, kind: "mention", hub: @hub)
    get "/ouvrir/notification/#{mention.id}"
    assert_redirected_to "/app/projects/#{@projet.id}/messages/#{message.id}"
    assert mention.reload.read_at
  end

  test "un calendrier de projet n'a pas d'écran à lui : la porte mène à son adresse, qui ouvre l'Agenda filtré sur le projet" do
    agenda = @projet.tools.find_by!(kind: "schedule").root_recording
    get "/ouvrir/recording/#{agenda.id}"
    assert_redirected_to "/schedules/#{agenda.id}"
    follow_redirect!
    assert_redirected_to "/app/agenda?projets=#{@projet.id}"
  end

  test "le chat d'un projet mène à son canal de la Messagerie" do
    salon = Current.set(user: @moi, hub: @hub) { @projet.install_tool!(kind: "campfire", creator: @moi).root_recording }
    get "/ouvrir/recording/#{salon.id}"
    assert_redirected_to "/app/messaging/channel/#{salon.id}"
  end

  test "les e-mails mènent à l'écran React, en URL absolue ; sans écran React, à la v1" do
    vue = VueMail.new
    message = @elements["Message"]
    assert_equal "http://example.org/app/projects/#{@projet.id}/messages/#{message.id}", vue.everything_item_url(message)
    todo = @elements["Todo"]
    assert_equal "http://example.org/app/projects/#{@projet.id}/todos/#{todo.id}", vue.everything_item_url(todo)

    agenda = @projet.tools.find_by!(kind: "schedule").root_recording
    assert_equal "http://example.org/schedules/#{agenda.id}", vue.everything_item_url(agenda)
  end

  test "chaque type de la table donne un lien d'e-mail absolu vers /app" do
    vue = VueMail.new
    @elements.each do |type, recording|
      url = vue.everything_item_url(recording)
      assert url.start_with?("http://example.org/app/"), "#{type} : #{url}"
    end
  end

  test "l'adresse v1 d'une mise à jour du Hill Chart mène à sa page React ; v1 gardée si l'outil Tâches est éteint" do
    post switch_hub_path(@hub)
    instantane = @elements["HillChartSnapshot"]
    get hill_chart_snapshot_path(instantane)
    assert_redirected_to "/app/projects/#{@projet.id}/tasks/hill-chart/snapshots/#{instantane.id}"

    Current.set(user: @moi, hub: @hub) { @projet.tools.find_by(kind: "todoset").update!(enabled: false) }
    get hill_chart_snapshot_path(instantane)
    assert_response :success
  end

  test "les adresses v1 d'un check-in mènent au projet en React" do
    post switch_hub_path(@hub)
    get questionnaire_path(@elements["Questionnaire"])
    assert_redirected_to "/app/projects/#{@projet.id}"
    get question_path(@elements["Question"])
    assert_redirected_to "/app/projects/#{@projet.id}"
  end

  # Un second tableau de rétrospective : `Retrospectives` ne lit que `?board=`
  # ou le premier tableau, le lien doit donc nommer le sien.
  test "deux tableaux de rétrospective : la rétro, son post-it et le tableau s'ouvrent sur LE bon" do
    second = Current.set(user: @moi, hub: @hub) { @projet.install_tool!(kind: "retrospective", name: "Rétros bis", creator: @moi).root_recording }
    retro2, note = Current.set(user: @moi, hub: @hub) do
      r = Retrospective.start!(second, creator: @moi, title: "Rétro bis", kind: "end_of_project")
      [ r, Recording.compose!(bucket: @projet, creator: @moi, parent: r, recordable: RetroNote.new(kind: "keep"), title: "Garder le paillage") ]
    end
    base = "/app/projects/#{@projet.id}/retrospectives"
    get "/ouvrir/recording/#{retro2.id}"
    assert_redirected_to "#{base}/#{retro2.id}?board=#{second.id}"
    get "/ouvrir/recording/#{retro2.id}?step=kiss"
    assert_redirected_to "#{base}/#{retro2.id}?board=#{second.id}&step=kiss"
    get "/ouvrir/recording/#{note.id}"
    assert_redirected_to "#{base}/#{retro2.id}?board=#{second.id}&step=kiss"
    get "/ouvrir/recording/#{second.id}"
    assert_redirected_to "#{base}?board=#{second.id}"
    get "/ouvrir/recording/#{@elements['Retrospective'].id}"
    assert_redirected_to "#{base}/#{@elements['Retrospective'].id}?board=#{@elements['RetrospectiveBoard'].id}"
  end

  test "deux tableaux de messages : le lien nomme le tableau, le message le retrouve seul" do
    second = Current.set(user: @moi, hub: @hub) { @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi).root_recording }
    get "/ouvrir/recording/#{second.id}"
    assert_redirected_to "/app/projects/#{@projet.id}/messages?tableau=#{second.id}"
  end

  # Les pages React ne lisent que `TachesDuProjet#todoset` : le premier outil
  # Tâches activé. Un second todoset, ou un outil éteint, garde sa page v1.
  test "un second todoset : ses tâches gardent le lien v1, celles du todoset lisible vont en React" do
    second = Current.set(user: @moi, hub: @hub) { @projet.install_tool!(kind: "todoset", name: "Tâches bis", creator: @moi).root_recording }
    liste2, tache2 = Current.set(user: @moi, hub: @hub) do
      l = Recording.compose!(bucket: @projet, creator: @moi, parent: second, recordable: Todolist.new, title: "Bis")
      [ l, Recording.compose!(bucket: @projet, creator: @moi, parent: l, recordable: Todo.new, title: "Tâche bis") ]
    end
    assert_equal @elements["Todoset"].id, TachesDuProjet.new(nil, @projet).todoset.id
    instantane2 = Current.set(user: @moi, hub: @hub) { Recording.compose!(bucket: @projet, creator: @moi, parent: second, recordable: HillChartSnapshot.new(positions: {}), title: "Bis") }
    [ second, liste2, tache2, instantane2 ].each { |r| assert_nil LienV2.app_path(r), r.recordable_type }
    [ "Todoset", "Todolist", "Todo", "HillChartSnapshot" ].each { |t| assert LienV2.app_path(@elements[t]), t }
    get "/ouvrir/recording/#{tache2.id}"
    assert_redirected_to @controller.view_context.my_task_open_path(tache2)
  end

  test "l'outil Tâches éteint : plus de page React pour ses tâches, le lien v1 est gardé" do
    Current.set(user: @moi, hub: @hub) { @projet.tools.find_by(kind: "todoset").update!(enabled: false) }
    Current.reset
    %w[Todoset Todolist Todo HillChartSnapshot].each { |t| assert_nil LienV2.app_path(@elements[t]), t }
  end

  test "un outil éteint ou masqué par le hub : messages, documents, cartes, boîtes gardent le lien v1" do
    inbox = Current.set(user: @moi, hub: @hub) { @projet.install_tool!(kind: "inbox", creator: @moi).root_recording }
    assert LienV2.app_path(@elements["Message"]) && LienV2.app_path(inbox)
    Current.set(user: @moi, hub: @hub) do
      %w[message_board vault card_table inbox].each { |k| @projet.tools.find_by(kind: k).update!(enabled: false) }
    end
    Current.reset
    %w[Message MessageBoard Document Vault CardTable CardColumn Card].each { |t| assert_nil LienV2.app_path(@elements[t]), t }
    assert_nil LienV2.app_path(inbox)
    assert LienV2.app_path(@elements["ScheduleEntry"])
    assert_equal message_path(@elements["Message"]), VueMail.new.everything_item_path(@elements["Message"])
  end

  test "le contexte d'un projet est calculé une fois par requête, pas une fois par ligne" do
    Current.reset
    LienV2.app_path(@elements["Todo"])
    sql = []
    compteur = ->(*, payload) { sql << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(compteur, "sql.active_record") do
      %w[Todolist Todoset Message Document CardTable].each { |t| LienV2.app_path(@elements[t]) }
    end
    # Le contexte est déjà là : plus aucune requête sur les outils, malgré cinq lignes.
    assert_empty sql.grep(/FROM "tools"/)
    assert_equal 1, Current.liens_v2.size
  end

  test "l'ancienne vue d'ensemble Administratif v1 mène à l'accueil React, structure et exercice gardés" do
    InterfaceGrant.create!(user: @moi, interface: "administratio", hub: @hub)
    post switch_hub_path(@hub)
    get administratio_overview_path
    assert_redirected_to "/app/administration"
    get administratio_overview_path(structure_id: 3, exercice: 2026, period: "2026-T4")
    assert_redirected_to "/app/administration?exercice=2026&periode=2026-T4&structure_id=3"
  end
end
