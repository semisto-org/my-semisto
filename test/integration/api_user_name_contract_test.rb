require "test_helper"

# #1063 (ISC-968 c) — LE CONTRAT DE NOM DE L'API, GELÉ.
#
# C'est le banc qui existe pour un défaut qu'on ne verrait pas autrement.
# `User#display_name` rend désormais le PRÉNOM, et il est le point de
# propagation du nom dans toute l'application : le rebrancher sur `name` dans un
# sérialiseur ferait renvoyer « Michael » à `terranova-cli` et à tout script
# existant là où ils lisaient « Michael Brasseur ». Aucune requête n'échouerait,
# aucun autre test ne rougirait — la fuite serait silencieuse et durable.
#
# CONTRE-ÉPREUVE (exigée par l'issue) : rebrancher `name:` sur `display_name`
# dans `MeController`, `PeopleController` ou `RecordingResource` fait rougir ce
# banc. Le relevé rouge est collé dans la PR.
#
# Chaque compte du montage porte un prénom ET un nom DIFFÉRENTS, sans quoi le
# banc passerait au vert par accident : un test qui ne peut pas distinguer les
# deux formes ne gèle rien.
class ApiUserNameContractTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @me.update!(first_name: "Michael", last_name: "Brasseur")
    @coequipiere = users(:two)
    @coequipiere.update!(first_name: "Marie-Claire", last_name: "Van den Berg")

    @projet = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                              creator: @me, access: "all_access")
    [ @me, @coequipiere ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }

    @todoset = @projet.install_tool!(kind: "todoset", creator: @me).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @me, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
    @task = Recording.compose!(bucket: @projet, creator: @me, parent: @selected_list,
                                recordable: Todo.new, title: "Tailler les pommiers")
    @task.recordable.assignees << @coequipiere

    @token = ApiToken.create!(user: @me, hub: @hub, name: "cli-1063")
  end

  def request_headers = { "Authorization" => "Bearer #{@token.raw_token}" }
  def corps = JSON.parse(response.body)

  # ── Le garde-fou du banc lui-même ─────────────────────────────────────────

  test "le montage sait distinguer un prénom d'un nom complet" do
    assert_equal "Michael", @me.display_name
    assert_equal "Michael Brasseur", @me.full_name
    refute_equal @me.display_name, @me.full_name,
                 "sans cette différence, ce banc passerait au vert quoi qu'on branche"
  end

  # ── /me ───────────────────────────────────────────────────────────────────

  test "/me rend le NOM COMPLET dans `name`, jamais le prénom" do
    get "/api/v1/me", headers: request_headers
    assert_response :success
    me = corps.fetch("me")

    assert_equal "Michael Brasseur", me["name"]
    refute_equal @me.display_name, me["name"], "`name` branché sur display_name = la fuite qu'on gèle"
  end

  test "/me AJOUTE first_name et last_name à côté de `name`" do
    get "/api/v1/me", headers: request_headers
    assert_equal "Michael", corps.dig("me", "first_name")
    assert_equal "Brasseur", corps.dig("me", "last_name")
  end

  # ── /projects/{id}/people ─────────────────────────────────────────────────

  test "les personnes d'un projet portent leur nom complet et leurs deux moitiés" do
    get "/api/v1/projects/#{@projet.id}/people", headers: request_headers
    assert_response :success
    marie = corps.fetch("people").find { |p| p["id"] == @coequipiere.id }

    assert_equal "Marie-Claire Van den Berg", marie["name"]
    assert_equal "Marie-Claire", marie["first_name"]
    assert_equal "Van den Berg", marie["last_name"]
  end

  # ── RecordingResource : assignés, organisateurs, participants ─────────────

  test "un assigné de tâche porte son nom complet dans l'API des recordings" do
    get "/api/v1/recordings/#{@task.id}", headers: request_headers
    assert_response :success
    assigned = corps.dig("recording", "todo", "assignees").first

    assert_equal "Marie-Claire Van den Berg", assigned["name"]
    assert_equal "Marie-Claire", assigned["first_name"]
    assert_equal "Van den Berg", assigned["last_name"]
  end

  test "organisateurs et participants d'une réunion portent leur nom complet" do
    calendar = @projet.install_tool!(kind: "schedule", creator: @me).root_recording
    meeting = Recording.compose!(bucket: @projet, creator: @me, parent: calendar,
                                 recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                 title: "Semisto Day")
    meeting.recordable.designate_organizers!([ @coequipiere.id ])

    get "/api/v1/recordings/#{meeting.id}", headers: request_headers
    assert_response :success
    organizer = corps.dig("recording", "event", "organizers").first

    assert_equal "Marie-Claire Van den Berg", organizer["name"]
    assert_equal "Marie-Claire", organizer["first_name"]
  end

  # ── Nova : le cas limite ──────────────────────────────────────────────────

  test "Nova s'appelle Nova dans l'API aussi, sans espace orphelin" do
    nova = User.nova
    @hub.memberships.find_or_create_by!(user: nova) { |m| m.role = "member" }
    @projet.project_memberships.find_or_create_by!(user: nova)

    get "/api/v1/projects/#{@projet.id}/people", headers: request_headers
    row = corps.fetch("people").find { |p| p["id"] == nova.id }
    assert_equal "Nova", row["name"]
    assert_nil row["last_name"]
  end

  # ── L'OpenAPI servi dit la même chose que le code ─────────────────────────

  test "l'OpenAPI décrit Person avec name = nom complet et ses deux moitiés" do
    get "/api/v1/openapi", headers: request_headers
    assert_response :success
    person = corps.dig("components", "schemas", "Person")

    assert person, "le schéma Person doit être servi"
    assert_equal %w[id name first_name last_name].sort, person["properties"].keys.sort
    assert_match(/full name/i, person.dig("properties", "name", "description"))
    assert_equal({ "$ref" => "#/components/schemas/Person" },
                 corps.dig("components", "schemas", "Recording", "properties", "todo",
                           "properties", "assignees", "items"))
  end
end
