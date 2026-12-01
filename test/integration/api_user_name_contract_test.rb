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
    @moi = users(:one)
    @moi.update!(first_name: "Michael", last_name: "Brasseur")
    @coequipiere = users(:two)
    @coequipiere.update!(first_name: "Marie-Claire", last_name: "Van den Berg")

    @projet = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                              creator: @moi, access: "all_access")
    [ @moi, @coequipiere ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }

    @todoset = @projet.install_tool!(kind: "todoset", creator: @moi).root_recording
    @liste = Recording.compose!(bucket: @projet, creator: @moi, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
    @tache = Recording.compose!(bucket: @projet, creator: @moi, parent: @liste,
                                recordable: Todo.new, title: "Tailler les pommiers")
    @tache.recordable.assignees << @coequipiere

    @jeton = ApiToken.create!(user: @moi, hub: @hub, name: "cli-1063")
  end

  def entetes = { "Authorization" => "Bearer #{@jeton.raw_token}" }
  def corps = JSON.parse(response.body)

  # ── Le garde-fou du banc lui-même ─────────────────────────────────────────

  test "le montage sait distinguer un prénom d'un nom complet" do
    assert_equal "Michael", @moi.display_name
    assert_equal "Michael Brasseur", @moi.full_name
    refute_equal @moi.display_name, @moi.full_name,
                 "sans cette différence, ce banc passerait au vert quoi qu'on branche"
  end

  # ── /me ───────────────────────────────────────────────────────────────────

  test "/me rend le NOM COMPLET dans `name`, jamais le prénom" do
    get "/api/v1/me", headers: entetes
    assert_response :success
    moi = corps.fetch("me")

    assert_equal "Michael Brasseur", moi["name"]
    refute_equal @moi.display_name, moi["name"], "`name` branché sur display_name = la fuite qu'on gèle"
  end

  test "/me AJOUTE first_name et last_name à côté de `name`" do
    get "/api/v1/me", headers: entetes
    assert_equal "Michael", corps.dig("me", "first_name")
    assert_equal "Brasseur", corps.dig("me", "last_name")
  end

  # ── /projects/{id}/people ─────────────────────────────────────────────────

  test "les personnes d'un projet portent leur nom complet et leurs deux moitiés" do
    get "/api/v1/projects/#{@projet.id}/people", headers: entetes
    assert_response :success
    marie = corps.fetch("people").find { |p| p["id"] == @coequipiere.id }

    assert_equal "Marie-Claire Van den Berg", marie["name"]
    assert_equal "Marie-Claire", marie["first_name"]
    assert_equal "Van den Berg", marie["last_name"]
  end

  # ── RecordingResource : assignés, organisateurs, participants ─────────────

  test "un assigné de tâche porte son nom complet dans l'API des recordings" do
    get "/api/v1/recordings/#{@tache.id}", headers: entetes
    assert_response :success
    assigne = corps.dig("recording", "todo", "assignees").first

    assert_equal "Marie-Claire Van den Berg", assigne["name"]
    assert_equal "Marie-Claire", assigne["first_name"]
    assert_equal "Van den Berg", assigne["last_name"]
  end

  test "organisateurs et participants d'une réunion portent leur nom complet" do
    calendrier = @projet.install_tool!(kind: "schedule", creator: @moi).root_recording
    reunion = Recording.compose!(bucket: @projet, creator: @moi, parent: calendrier,
                                 recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                 title: "Semisto Day")
    reunion.recordable.designate_organizers!([ @coequipiere.id ])

    get "/api/v1/recordings/#{reunion.id}", headers: entetes
    assert_response :success
    organisateur = corps.dig("recording", "event", "organizers").first

    assert_equal "Marie-Claire Van den Berg", organisateur["name"]
    assert_equal "Marie-Claire", organisateur["first_name"]
  end

  # ── Nova : le cas limite ──────────────────────────────────────────────────

  test "Nova s'appelle Nova dans l'API aussi, sans espace orphelin" do
    nova = User.nova
    @hub.memberships.find_or_create_by!(user: nova) { |m| m.role = "member" }
    @projet.project_memberships.find_or_create_by!(user: nova)

    get "/api/v1/projects/#{@projet.id}/people", headers: entetes
    ligne = corps.fetch("people").find { |p| p["id"] == nova.id }
    assert_equal "Nova", ligne["name"]
    assert_nil ligne["last_name"]
  end

  # ── L'OpenAPI servi dit la même chose que le code ─────────────────────────

  test "l'OpenAPI décrit Person avec name = nom complet et ses deux moitiés" do
    get "/api/v1/openapi", headers: entetes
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
