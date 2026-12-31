require "test_helper"

# #731 — UN seul QG par hub (ISC-38), et un agenda du hub fiable : « Événements
# du hub » crée dans le QG, ses événements se voient de tout le hub, et le menu
# « Déplacer vers » propose l'Agenda du hub en tête.
class HubHqSingletonTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)
    @hub.memberships.find_or_create_by!(user: @user) { |m| m.role = "admin" }
    @hq = @hub.ensure_hq!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── Invariant modèle + DB ──────────────────────────────────────────────────

  test "a second hq project is refused by the model AND by the DB index" do
    second = @hub.projects.new(name: "Faux QG", kind: "hq", creator: @user)
    assert_not second.valid?
    assert_match "un seul QG", second.errors[:kind].join

    # Passage en force sous la validation : l'index unique partiel arrête aussi.
    # (`insert_all!`, pas `insert_all` — ce dernier avale le conflit en DO NOTHING.)
    assert_raises(ActiveRecord::RecordNotUnique) do
      Project.insert_all!([ { hub_id: @hub.id, name: "Forcé", kind: "hq", access: "all_access",
                             status: "active", creator_id: @user.id,
                             created_at: Time.current, updated_at: Time.current } ])
    end
  end

  test "ensure_hq! stays idempotent and deterministic" do
    assert_equal @hq, @hub.ensure_hq!(@user)
    assert_equal @hq, @hub.hq_project
  end

  # ── Le formulaire et les deux surfaces de création ─────────────────────────

  test "the new-project form does not offer hq and a forged hq POST falls back to circle" do
    # Le formulaire est celui de l'app React : la page v1 y redirige, et la liste des types qu'il
    # propose (GET /api/v1/my/projects/new) n'a ni le QG ni la formation.
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    types = JSON.parse(response.body).dig("new_project", "types").map { _1["value"] }
    assert_not_includes types, "hq"
    assert_equal Project::FORM_KINDS, types

    post projects_path, params: { project: { name: "Tentative QG", kind: "hq" } }
    assert_equal "circle", Project.find_by(name: "Tentative QG").kind
  end

  test "the API refuses kind hq on create and update" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "t", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    post "/api/v1/projects", headers: auth, params: { name: "QG pirate", kind: "hq" }
    assert_response :unprocessable_content
    assert_equal "hq_reserved", JSON.parse(response.body).dig("error", "code")

    project = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @user)
    patch "/api/v1/projects/#{project.id}", headers: auth, params: { kind: "hq" }
    assert_response :unprocessable_content
    assert_equal "circle", project.reload.kind
  end

  # ── L'agenda du hub ────────────────────────────────────────────────────────

  test "Événements du hub creates in the HQ project and the event is visible hub-wide" do
    post calendar_events_path, params: {
      target_project_id: "hub",
      schedule_entry: { title: "AG d'automne", starts_at: Date.current.noon, all_day: "1" }
    }
    recording = Recording.find_by(title: "AG d'automne")
    assert_equal @hq.id, recording.bucket_id

    # Visible d'un membre du hub qui n'est PAS membre du projet QG (all_access).
    other = users(:two)
    @hub.memberships.find_or_create_by!(user: other) { |m| m.role = "member" }
    assert_not @hq.members.include?(other)
    sign_in_as other
    post switch_hub_path(@hub)
    get calendar_path(scope: "everyone", ancienne: 1)
    assert_match "AG d&#39;automne", response.body
  end

  test "the composer defaults to Agenda du hub even when the calendar is filtered" do
    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    project.install_tool!(kind: "schedule", creator: @user)

    get new_calendar_event_path(project_ids: [ project.id ], ancienne: 1)
    assert_response :success
    assert_select "[data-testid=target-project-select] option[selected][value=hub]", 1
  end

  # ── Déplacer vers l'Agenda du hub ──────────────────────────────────────────

  # La page d'un message d'un projet ordinaire est celle de l'app React (#293) (« Agenda du hub en tête des
  # destinations » s'y prouve dans `api_gestes_de_l_element_test`) ; la v1 sert encore celle d'une session
  # Academy, et son menu Déplacer (partial partagé `shared/_recording_management`) reste prouvé ici.
  test "the move menu offers Agenda du hub first and the move lands in the HQ" do
    session = session_academy!(hub: @hub, user: @user, name: "Session source")
    board = session.install_tool!(kind: "message_board", creator: @user).root_recording
    message = Recording.compose!(bucket: session, creator: @user, parent: board,
                                 recordable: Message.new, title: "Annonce à hisser")

    get message_path(message)
    assert_response :success
    assert_select "[data-testid=spine-move] optgroup[label=?]", "Agenda du hub" do
      assert_select "option[value=?]", @hq.id.to_s
    end
    # L'optgroup QG vient AVANT la liste des projets.
    body = response.body
    assert_operator body.index("Agenda du hub"), :<, body.index("Tous les projets")

    patch move_recording_path(message), params: { target_project_id: @hq.id }
    assert_equal @hq.id, message.reload.bucket_id
  end
end
