require "test_helper"

class RecordingsApiTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    @board = Recording.compose!(bucket: @project, creator: @user, recordable: MessageBoard.new, title: "Board")
  end

  test "requires a valid token" do
    get "/api/v1/recordings"
    assert_response :unauthorized
  end

  test "lists recordings in the current hub" do
    get "/api/v1/recordings", headers: @auth
    assert_response :success
    assert JSON.parse(response.body)["recordings"].any? { |r| r["id"] == @board.id }
  end

  test "creates a Message through the polymorphic endpoint" do
    assert_difference -> { Message.count } => 1, -> { Recording.count } => 1 do
      post "/api/v1/recordings",
           params: { type: "Message", project_id: @project.id, parent_id: @board.id, title: "Hi", body: "<div>yo</div>" },
           headers: @auth
    end
    assert_response :created
    rec = JSON.parse(response.body)["recording"]
    assert_equal "Message", rec["recordable_type"]
    assert_equal "Hi", rec["title"]
  end

  # ISC-585 — le corps riche sort en HTML tel que stocké : la sonde « zéro lien
  # notion » (vague 11.3) lit les hrefs, qu'un rendu texte brut effacerait.
  test "exposes the rich-text body as stored HTML, hrefs included" do
    vault = Recording.compose!(bucket: @project, creator: @user, recordable: Vault.new, title: "Coffre")
    doc = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                             recordable: Document.new(body: '<div>voir <a href="https://exemple.org/p">la page</a></div>'),
                             title: "Doc")
    get "/api/v1/recordings/#{doc.id}", headers: @auth
    assert_response :success
    body = JSON.parse(response.body).dig("recording", "body")
    assert_includes body, 'href="https://exemple.org/p"'
  end

  # Le plafond de page est 100 : sans `offset`, le 101ᵉ recording d'un projet
  # était invisible à toute sonde — découvert par la sonde ISC-585.
  test "offset paginates past the 100-recordings page cap" do
    ids = 3.times.map { |i| Recording.compose!(bucket: @project, creator: @user, recordable: MessageBoard.new, title: "B#{i}").id }
    get "/api/v1/recordings?offset=1", headers: @auth
    assert_response :success
    returned = JSON.parse(response.body)["recordings"].map { |r| r["id"] }
    assert_not_includes returned, ids.last, "offset=1 must skip the newest recording"
    assert_includes returned, ids.first
  end

  test "a recordable without a rich-text body has no body key" do
    get "/api/v1/recordings/#{@board.id}", headers: @auth
    assert_response :success
    assert_not JSON.parse(response.body)["recording"].key?("body")
  end

  test "hub isolation: cannot read a recording from another hub" do
    other = Project.create!(hub: hubs(:catalunya), name: "O", kind: "circle", creator: @user)
    rec = Recording.compose!(bucket: other, creator: @user, recordable: MessageBoard.new, title: "X")
    get "/api/v1/recordings/#{rec.id}", headers: @auth
    assert_response :not_found
  end

  test "openapi spec is served and lists every recordable type" do
    get "/api/v1/openapi"
    assert_response :success
    enum = JSON.parse(response.body).dig("components", "schemas", "Recording", "properties", "recordable_type", "enum")
    assert_equal Recording::RECORDABLE_TYPES.sort, enum.sort
  end

  test "API completeness: every recordable type has a builder and an OpenAPI entry" do
    enum = OpenapiGenerator.call.dig("components", "schemas", "Recording", "properties", "recordable_type", "enum")
    Recording::RECORDABLE_TYPES.each do |type|
      assert Api::V1::RecordingsController::BUILDERS.key?(type), "#{type} lacks an API builder"
      assert_includes enum, type, "#{type} missing from OpenAPI"
    end
  end

  # 1051 — une question de check-in expose son rendez-vous (cadence, heure,
  # pause) et sa sélection d'interrogés via son recording — la surface API de
  # QuestionParticipant.
  test "a Question recording carries its schedule and participant selection" do
    questionnaire = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
    question = Recording.compose!(bucket: @project, creator: @user, parent: questionnaire,
                                  recordable: Question.new(frequency: "daily", ask_hour: 14), title: "Standup ?")
    QuestionParticipant.create!(question_recording: question, user: @user)

    get "/api/v1/recordings/#{question.id}", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)["recording"]
    assert_equal "daily", body.dig("question", "frequency")
    assert_equal 14, body.dig("question", "ask_hour")
    assert_equal false, body.dig("question", "paused")
    assert_equal [ @user.id ], body.dig("question", "participant_ids")
  end

  # #1141 — `askable` dit POURQUOI une question ne part plus. `paused: false` ne
  # l'expliquait pas : une question non mise en pause se tait aussi quand son
  # outil est éteint. Sans ce champ, Nova ne pouvait que constater le silence.
  test "a Question recording says whether it can still be asked" do
    montrer_types!("questionnaire")
    outil = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user)
    question = Recording.compose!(bucket: @project, creator: @user, parent: outil.root_recording,
                                  recordable: Question.new(frequency: "daily"), title: "Ça va ?")

    get "/api/v1/recordings/#{question.id}", headers: @auth
    assert_response :success
    assert_equal true, JSON.parse(response.body)["recording"].dig("question", "askable")

    outil.update!(enabled: false)
    get "/api/v1/recordings/#{question.id}", headers: @auth
    assert_response :success
    corps = JSON.parse(response.body)["recording"]
    assert_equal false, corps.dig("question", "askable"), "outil éteint : la question ne part plus"
    assert_equal false, corps.dig("question", "paused"), "et ce n'est PAS une pause admin — d'où le champ"
  ensure
    restaurer_types_masques!
  end

  # Le champ est documenté : un client qui lit le schéma sait qu'il existe et ce
  # qu'il veut dire, sans lire notre code.
  test "the OpenAPI schema documents question.askable" do
    get "/api/v1/openapi.json", headers: @auth
    assert_response :success
    question = JSON.parse(response.body).dig("components", "schemas", "Recording", "properties", "question")
    assert question, "le schéma Recording doit décrire le bloc question"
    assert_equal "boolean", question.dig("properties", "askable", "type")
    assert_match(/Check-ins tool switched off/, question.dig("properties", "askable", "description"))
  end
end
