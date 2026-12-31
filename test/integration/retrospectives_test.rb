require "test_helper"

# L'outil « Rétrospective » (2026-10-27) — la trame de rétro de fin de projet de
# Michael jouée dans un projet : la liste des rétros, la page guidée (fiche
# projet préremplie, timeline, AAR, KISS et gommettes, actions devenues tâches,
# suivi), et la même chose par l'API.
class RetrospectivesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    # La page v1 d'une rétro, son formulaire « nouvelle » et ses post-its redirigent vers l'app React
    # (`RedirectionReact`, prouvé dans `redirections_react_test.rb` ; `Retrospective*.test.tsx` pour
    # l'écran), SAUF pour une session Academy : c'est là que ce banc mesure la page v1.
    @project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "academy", creator: @user,
                               starts_on: Date.new(2026, 3, 1), ends_on: Date.new(2026, 9, 30))
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @autre)
    @tool = @project.install_tool!(kind: "retrospective", creator: @user)
    @board = @tool.root_recording
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def nouvelle_retro(**attrs) = Retrospective.start!(@board, creator: @user, **attrs)

  test "l'outil s'ajoute à un projet et sa tuile mène à la liste des rétros" do
    assert_includes Tool.dock_installable_kinds_for(@hub), "retrospective"
    assert_equal "Rétrospective", @board.title

    # La tuile se lit sur la page d'un projet ordinaire (celle d'une session Academy est celle de sa lentille).
    project = Project.create!(hub: @hub, name: "Verger de l'école", kind: "design", creator: @user)
    project.project_memberships.create!(user: @user)
    table = project.install_tool!(kind: "retrospective", creator: @user).root_recording
    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", retrospective_board_path(table)

    get retrospective_board_path(table, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=retro-new][href=?]", new_retrospective_board_retrospective_path(table)
  end

  test "créer une rétro préremplit la fiche projet et ouvre la page guidée" do
    get new_retrospective_board_retrospective_path(@board)
    assert_response :success

    assert_difference -> { Recording.where(recordable_type: "Retrospective").count }, 1 do
      post retrospective_board_retrospectives_path(@board),
           params: { retrospective: { kind: "end_of_project", title: "", held_on: "2026-11-10", facilitator_id: @autre.id } }
    end
    recording = Recording.where(recordable_type: "Retrospective").order(:id).last
    assert_redirected_to retrospective_path(recording)
    retro = recording.recordable
    assert_equal "Rétro de fin de projet", recording.title
    assert_equal @autre, retro.facilitator
    assert_equal Date.new(2026, 11, 10), retro.held_on
    assert_equal "Jardin de l'école", retro.sheet(:client, :planned)
    assert_match "01/03/2026", retro.sheet(:dates, :planned)
    assert_match @autre.display_name, retro.sheet(:team, :planned)

    get retrospective_path(recording)
    assert_response :success
    assert_select "[data-testid=retro-section-preparation]"
    assert_select "[data-testid=retro-section-etape-1]", 0, "une étape par écran"
    assert_select "[data-testid=retro-step-prep][aria-current=step]"
    assert_select "[data-testid=retro-next][href=?]", retrospective_path(recording, step: "timeline")
    assert_select "[data-testid=retro-previous]", 0
    assert_select "[data-testid=retro-sheet] textarea", Retrospective::SHEET_ROWS.size * 2
    assert_select "form[action=?]", retrospective_comments_path(recording)

    { "timeline" => "etape-1", "aar" => "etape-2", "kiss" => "etape-3", "decisions" => "etape-4", "follow" => "suivi" }.each do |step, section|
      get retrospective_path(recording, step: step)
      assert_select "[data-testid=retro-section-#{section}]"
      assert_select "[data-testid=retro-section-preparation]", 0
    end
    assert_select "[data-testid=retro-next]", 0, "la dernière étape n'a pas de suivante"
    get retrospective_path(recording, step: "aar")
    assert_select "[data-testid=retro-aar] textarea", Retrospective::AAR_AXES.size * Retrospective::AAR_COLUMNS.size
    assert_select "[data-testid=retro-previous][href=?]", retrospective_path(recording, step: "timeline")
  end

  test "les champs s'enregistrent un par un, les clés inconnues sont ignorées" do
    recording = nouvelle_retro
    patch retrospective_path(recording), as: :json, params: {
      retrospective: { aar: { time_budget: { why: "Devis trop serré", pirate: "x" } }, tensions: "La palette",
                       checklist: { archive: "1", thanks: "0" }, project_sheet: { hours: { planned: "40 h" } } }
    }
    assert_response :success
    retro = recording.reload.recordable
    assert_equal "Devis trop serré", retro.aar_cell(:time_budget, :why)
    assert_nil retro.aar.dig("time_budget", "pirate")
    assert_equal "La palette", retro.tensions
    assert retro.checked?(:archive)
    assert_not retro.checked?(:thanks)
    assert_equal "40 h", retro.sheet(:hours, :planned)
    assert_equal "Jardin de l'école", retro.sheet(:client, :planned), "une cellule voisine ne s'efface pas"
  end

  test "les post-its se collent, et chacun a trois gommettes par rétro" do
    recording = nouvelle_retro
    post retrospective_retro_notes_path(recording), params: { retro_note: { kind: "high", text: "Visite de terrain" } }
    assert_redirected_to retrospective_path(recording, step: "timeline")
    %w[keep improve start stop].each_with_index do |kind, i|
      post retrospective_retro_notes_path(recording), params: { retro_note: { kind: kind, text: "Piste #{i}" } }
    end
    notes = recording.recordable.notes
    assert_equal 5, notes.size
    tracks = notes.select { _1.recordable.kiss? }

    tracks.first(3).each { |n| patch vote_retro_note_path(n) }
    assert_equal 0, recording.recordable.votes_left(@user)
    patch vote_retro_note_path(tracks.last)
    assert_equal 0, tracks.last.reload.recordable.votes_count, "pas de quatrième gommette"
    patch vote_retro_note_path(tracks.first)
    assert_equal 1, recording.recordable.votes_left(@user), "revoter retire le vote"

    get retrospective_path(recording, step: "kiss")
    assert_select "[data-testid=retro-note]", 4
    assert_select "[data-testid=retro-vote]", 4
    get retrospective_path(recording, step: "timeline")
    assert_select "[data-testid=retro-note]", 1
  end

  test "une action décidée devient une tâche du projet, trois au plus" do
    recording = nouvelle_retro(title: "Rétro École")
    assert_difference -> { Recording.where(recordable_type: "Todo", bucket: @project).count }, 1 do
      post retrospective_retro_actions_path(recording),
           params: { retro_action: { title: "Faire valider la palette", assignee_ids: [ @autre.id ], due_on: "2026-12-01" } }
    end
    retro = recording.reload.recordable
    list = retro.actions_list
    assert_equal "Tâches : Rétro École", list.title
    assert_equal "Todoset", list.parent.recordable_type, "le projet sans To-dos en reçoit un"
    action = retro.actions.first
    assert_equal [ @autre ], action.recordable.assignees.to_a
    assert_equal Date.new(2026, 12, 1), action.recordable.due_on

    2.times { |i| post retrospective_retro_actions_path(recording), params: { retro_action: { title: "Action #{i}", due_on: "2026-12-02" } } }
    post retrospective_retro_actions_path(recording), params: { retro_action: { title: "De trop" } }
    assert_equal 3, retro.actions.size
    follow_redirect!
    assert_select "[data-testid=retro-action]", 3
    assert_select "[data-testid=retro-actions-full]"
  end

  test "une action ne se pose pas sur quelqu'un qui ne voit pas le projet, même par un formulaire forgé" do
    recording = nouvelle_retro(title: "Rétro École")
    elsewhere = User.create!(email_address: "catalunya-seulement@exemple.org", full_name: "Jordi Exemple", password: SecureRandom.hex(16))
    hubs(:catalunya).memberships.create!(user: elsewhere, role: "member")
    assert_no_difference -> { Recording.where(recordable_type: "Todo").count } do
      post retrospective_retro_actions_path(recording),
           params: { retro_action: { title: "Fuite", assignee_ids: [ elsewhere.id ], due_on: "2026-12-01" } }
    end
    assert_equal I18n.t("retrospectives.flash.action_assignee_not_member"), flash[:alert]
    assert_empty recording.reload.recordable.actions
  end

  test "la rétro de suivi reprend la trame à la date de la visite" do
    recording = nouvelle_retro
    recording.recordable.update!(follow_up_on: Date.new(2027, 10, 1))
    post follow_up_retrospective_path(recording)
    followed = Recording.where(recordable_type: "Retrospective").order(:id).last
    assert_redirected_to retrospective_path(followed)
    assert followed.recordable.follow_up?
    assert_equal Date.new(2027, 10, 1), followed.recordable.held_on
    get retrospective_path(followed)
    assert_select "[data-testid=retro-next][href=?]", retrospective_path(followed, step: "observations")
    get retrospective_path(followed, step: "observations")
    assert_select "[data-testid=retro-section-observations]"
  end

  test "un post-it retiré revient à sa rétro" do
    recording = nouvelle_retro
    note = recording.recordable.add_note!(kind: "low", text: "Retard", creator: @user)
    patch trash_recording_path(note)
    assert_redirected_to retrospective_path(recording, step: "timeline")
    assert_empty recording.recordable.notes
  end

  test "l'API crée une rétro, la remplit, vote et décide une action" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    post "/api/v1/recordings", headers: auth, params: { type: "Retrospective", project_id: @project.id, parent_id: @board.id, held_on: "2026-11-12" }
    assert_response :created
    id = response.parsed_body.dig("recording", "id")
    assert_equal "Jardin de l'école", response.parsed_body.dig("recording", "retrospective", "project_sheet", "client", "planned")

    patch "/api/v1/recordings/#{id}", headers: auth, params: { aar: { quality: { lesson: "Phaser plus tôt" } }, client_rating: "9/10" }
    assert_response :success
    assert_equal "Phaser plus tôt", response.parsed_body.dig("recording", "retrospective", "aar", "quality", "lesson")
    assert_equal "9/10", response.parsed_body.dig("recording", "retrospective", "client_rating")

    post "/api/v1/recordings", headers: auth, params: { type: "RetroNote", project_id: @project.id, parent_id: id, kind: "start", title: "Envoyer un compte-rendu" }
    assert_response :created
    note_id = response.parsed_body.dig("recording", "id")
    patch "/api/v1/recordings/#{note_id}", headers: auth, params: { voted: true }
    assert_response :success
    assert_equal 1, response.parsed_body.dig("recording", "retro_note", "votes_count")

    post "/api/v1/recordings", headers: auth, params: { type: "RetroNote", project_id: @project.id, parent_id: @board.id, kind: "start", title: "X" }
    assert_response :unprocessable_content

    post "/api/v1/recordings", headers: auth, params: { type: "Todo", project_id: @project.id, parent_id: id, title: "Envoyer le CR", due_on: "2026-12-01", assignee_ids: [ @autre.id ] }
    assert_response :created
    get "/api/v1/recordings/#{id}", headers: auth
    actions = response.parsed_body.dig("recording", "retrospective", "actions")
    assert_equal [ "Envoyer le CR" ], actions.map { _1["title"] }
    assert_equal [ @autre.id ], actions.first["assignee_ids"]
  end
end
