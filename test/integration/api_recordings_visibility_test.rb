require "test_helper"

# ISC-374 — la spine API respecte l'accès projet.
#
# `Api::V1::RecordingsController` scopait sur `Recording.in_hub` seulement : tout
# membre du hub lisait ET écrivait les recordings de projets `invite_only` où il
# n'était pas invité. La règle existait pourtant déjà — `Recording.visible_to`,
# consommée depuis juin par la recherche, Everything, les rapports et l'activité.
# L'API était le seul chemin qui ne l'appelait pas.
#
# Ces probes sont négatives par construction : elles échouent si la règle est
# retirée. Et elles vérifient le CODE de refus autant que le refus.
#
# ── #1170 (2026-09-11) — LA RÈGLE A CHANGÉ DE FORME, PAS DE FORCE ─────────────
#
# « Un 403 confirmerait l'existence de ce qu'on n'a pas le droit de voir » valait
# tant qu'un projet `invite_only` était SECRET. Il ne l'est plus : décision de
# Michael du 2026-09-09, « il n'y aurait pas de projet secret dans Terranova ».
# Tout membre du hub a le droit de LIRE tout projet de son hub ; `invite_only` ne
# gouverne plus que l'ÉCRITURE. Les refus de ce banc passent donc de 404 à **403
# `read_only_project`**, et le `show` répond 200 — c'est le renversement, pas un
# relâchement. Ce qui n'a pas bougé d'un iota, et que ce banc garde toujours :
# l'INDEX (borné à `Recording.visible_to`, ISC-1073) et l'isolation inter-hubs.
class ApiRecordingsVisibilityTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)     # admin du hub wallonie
    @member = users(:two)    # simple membre du hub, PAS membre du projet privé
    @hub = hubs(:wallonie)

    @private_project = Project.create!(hub: @hub, name: "Dossier sensible", kind: "circle",
                                       creator: @admin, access: "invite_only")
    @board = Recording.compose!(bucket: @private_project, creator: @admin,
                                recordable: MessageBoard.new, title: "Annonces")
    @message = Recording.compose!(bucket: @private_project, creator: @admin, parent: @board,
                                  recordable: Message.new, title: "Salaires 2026")

    @open_project = Project.create!(hub: @hub, name: "Chantier ouvert", kind: "circle",
                                    creator: @admin, access: "all_access")
    @open_board = Recording.compose!(bucket: @open_project, creator: @admin,
                                     recordable: MessageBoard.new, title: "Ouvert")

    @member_auth = auth_for(@member)
    @admin_auth = auth_for(@admin)
  end

  # ── Les cinq verbes, pour un non-membre ────────────────────────────────────

  test "index omits the recordings of an invite_only project the caller is not in" do
    get "/api/v1/recordings", headers: @member_auth
    assert_response :success

    ids = JSON.parse(response.body)["recordings"].map { |r| r["id"] }
    assert_not_includes ids, @message.id, "un message d'un projet invite_only a fuité dans l'index"
    assert_not_includes ids, @board.id
    assert_includes ids, @open_board.id, "le projet all_access doit rester visible"
  end

  test "show returns 200 — depuis #1170, il n'y a pas de projet secret" do
    get "/api/v1/recordings/#{@message.id}", headers: @member_auth
    assert_response :success
    assert_equal @message.id, JSON.parse(response.body).dig("recording", "id")
  end

  test "create refuses to compose into a project the caller cannot WRITE" do
    assert_no_difference -> { Recording.count } do
      post "/api/v1/recordings",
           params: { type: "Todoset", project_id: @private_project.id, title: "Infiltration" },
           headers: @member_auth
    end
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
  end

  # #1170 — CE REFUS-CI CHANGE DE RAISON, et c'est ce qui compte. Il tenait par
  # la visibilité (le parent sortait du scope) ; il tient maintenant par la
  # COHÉRENCE DE LA SPINE : un parent doit vivre dans le projet cible, secret ou
  # pas. Le refus est explicite (422 `parent_not_in_project`), plus un 404 de
  # circonstance.
  test "create refuses a parent_id pointing outside the target project" do
    assert_no_difference -> { Recording.count } do
      post "/api/v1/recordings",
           params: { type: "Message", project_id: @open_project.id,
                     parent_id: @board.id, title: "Greffe" },
           headers: @member_auth
    end
    assert_response :unprocessable_content
    assert_equal "parent_not_in_project", JSON.parse(response.body).dig("error", "code")
  end

  test "update is refused and leaves the record untouched" do
    patch "/api/v1/recordings/#{@message.id}", params: { title: "Réécrit" }, headers: @member_auth
    assert_response :forbidden
    assert_equal "Salaires 2026", @message.reload.title
  end

  test "destroy is refused and does not trash the record" do
    delete "/api/v1/recordings/#{@message.id}", headers: @member_auth
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_equal "active", @message.reload.status
  end

  # ── Ce que la règle doit continuer d'autoriser ─────────────────────────────

  test "being invited to the project opens all five verbs" do
    @private_project.project_memberships.create!(user: @member)

    get "/api/v1/recordings", headers: @member_auth
    assert_includes JSON.parse(response.body)["recordings"].map { |r| r["id"] }, @message.id

    get "/api/v1/recordings/#{@message.id}", headers: @member_auth
    assert_response :success

    post "/api/v1/recordings",
         params: { type: "Message", project_id: @private_project.id,
                   parent_id: @board.id, title: "Ma contribution" },
         headers: @member_auth
    assert_response :created
    sien = JSON.parse(response.body)["recording"]["id"]

    # #793 — la correction porte sur SON message : depuis cette issue, réécrire
    # celui d'un autre est refusé (créateur ou admin du hub, relevé
    # 02-messageboard §« Edit a message »). Ce test mesure la VISIBILITÉ ouverte
    # par l'adhésion, pas le droit de réécrire ce qu'un autre a écrit.
    patch "/api/v1/recordings/#{sien}", params: { title: "Ma contribution (révisée)" },
          headers: @member_auth
    assert_response :success

    delete "/api/v1/recordings/#{@message.id}", headers: @member_auth
    assert_response :no_content
  end

  test "a hub admin sees invite_only projects without being a project member" do
    assert_not_includes @private_project.members, @admin_without_membership = @admin

    get "/api/v1/recordings/#{@message.id}", headers: @admin_auth
    assert_response :success
  end

  # ── Isolation inter-hubs : la règle d'accès ne l'affaiblit pas (ISC-4/40) ──

  test "an all_access project of another hub stays invisible" do
    other_hub = hubs(:catalunya)
    foreign_project = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle",
                                      creator: @admin, access: "all_access")
    foreign = Recording.compose!(bucket: foreign_project, creator: @admin,
                                 recordable: MessageBoard.new, title: "Étranger")

    get "/api/v1/recordings", headers: @admin_auth
    assert_not_includes JSON.parse(response.body)["recordings"].map { |r| r["id"] }, foreign.id

    get "/api/v1/recordings/#{foreign.id}", headers: @admin_auth
    assert_response :not_found
  end

  private

  def auth_for(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "probe-#{user.id}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end
end
