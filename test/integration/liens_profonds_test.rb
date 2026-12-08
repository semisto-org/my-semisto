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
      "Message" => "/app/projets/#{p}/messages/#{@elements['Message'].id}",
      "MessageBoard" => "/app/projets/#{p}/messages",
      "Document" => "/app/projets/#{p}/documents/document/#{@elements['Document'].id}",
      "Vault" => "/app/projets/#{p}/documents/#{@elements['Vault'].id}",
      "Todo" => "/app/projets/#{p}/todos/#{@elements['Todo'].id}",
      "Todolist" => "/app/projets/#{p}/todolists/#{@elements['Todolist'].id}",
      "Todoset" => "/app/projets/#{p}/taches",
      "ScheduleEntry" => "/app/events/#{@elements['ScheduleEntry'].id}",
      "Retrospective" => "/app/projets/#{p}/retrospectives/#{@elements['Retrospective'].id}",
      "RetrospectiveBoard" => "/app/projets/#{p}/retrospectives",
      "CardTable" => "/app/projets/#{p}/tableaux/#{@elements['CardTable'].id}",
      "CardColumn" => "/app/projets/#{p}/colonnes/#{@elements['CardColumn'].id}",
      "Card" => "/app/projets/#{p}/cartes/#{@elements['Card'].id}",
      "Questionnaire" => "/app/projets/#{p}",
      "Question" => "/app/projets/#{p}"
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
    assert_redirected_to "/app/projets/#{@projet.id}/messages/#{message.id}"
    assert mention.reload.read_at
  end

  test "un type sans écran React garde sa page v1, par la même porte" do
    salon = Current.set(user: @moi, hub: @hub) { @projet.install_tool!(kind: "campfire", creator: @moi).root_recording }
    get "/ouvrir/recording/#{salon.id}"
    assert_redirected_to "/campfires/#{salon.id}"
  end

  test "les e-mails mènent à l'écran React, en URL absolue ; sans écran React, à la v1" do
    vue = VueMail.new
    message = @elements["Message"]
    assert_equal "http://example.org/app/projets/#{@projet.id}/messages/#{message.id}", vue.everything_item_url(message)
    todo = @elements["Todo"]
    assert_equal "http://example.org/app/projets/#{@projet.id}/todos/#{todo.id}", vue.everything_item_url(todo)

    salon = Current.set(user: @moi, hub: @hub) { @projet.install_tool!(kind: "campfire", creator: @moi).root_recording }
    assert_equal "http://example.org/campfires/#{salon.id}", vue.everything_item_url(salon)
  end

  test "chaque type de la table donne un lien d'e-mail absolu vers /app" do
    vue = VueMail.new
    @elements.each do |type, recording|
      url = vue.everything_item_url(recording)
      assert url.start_with?("http://example.org/app/"), "#{type} : #{url}"
    end
  end

  test "les adresses v1 d'un check-in mènent au projet en React" do
    post switch_hub_path(@hub)
    get questionnaire_path(@elements["Questionnaire"])
    assert_redirected_to "/app/projets/#{@projet.id}"
    get question_path(@elements["Question"])
    assert_redirected_to "/app/projets/#{@projet.id}"
  end

  test "l'ancienne vue d'ensemble Administratif v1 mène à l'accueil React, structure et exercice gardés" do
    InterfaceGrant.create!(user: @moi, interface: "administratio", hub: @hub)
    post switch_hub_path(@hub)
    get administratio_overview_path
    assert_redirected_to "/app/administratif"
    get administratio_overview_path(structure_id: 3, exercice: 2026, period: "2026-T4")
    assert_redirected_to "/app/administratif?exercice=2026&structure_id=3"
  end
end
