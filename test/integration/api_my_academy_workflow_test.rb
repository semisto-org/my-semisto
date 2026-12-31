require "test_helper"

# v2 : l'onglet « Workflow » d'une session (`GET /api/v1/my/academy/sessions/:id/workflow`),
# lu comme l'écran v1 `participant_lists/workflows#show`. Ce que ce banc gèle :
# - la garde de l'écran v1 : membre de la session, jamais une session fermée
#   ni un autre hub, aucun grant academio ;
# - la matière : étapes avant le lancement, prérequis de publication, rôles,
#   échéances par phase avec leurs libellés v1, l'aperçu d'un email à relire ;
# - les gestes passent par les portes existantes.
class ApiMyAcademyWorkflowTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:two)
    @other_one = users(:one)
    memberships(:one_wallonie).update_column(:role, "member")
    memberships(:two_wallonie).update_column(:role, "member")
    @type = @hub.training_types.create!(name: "Concepteur·rice de forêts comestibles", color: "#EF4444")
    @activity = Project.create!(hub: @hub, name: "CFC 2027", kind: "academy", academy_status: "confirmed",
                                registration_mode: "closed", creator: @me, access: "invite_only", training_type: @type)
    @activity.project_memberships.create!(user: @me)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def step!(title, anchor:, offset: 0, phase: "before")
    @type.workflow_steps.create!(title: title, phase: phase, anchor: anchor, offset_days: offset, at_time: "09:00", position: @type.workflow_steps.count)
  end

  def email!(step, subject, send_mode: "auto", recipients: %w[participants])
    step.actions.create!(kind: "email", title: subject, subject: subject, body: "<p>Bonjour {prenom}</p><script>alert(1)</script>",
                         recipients: recipients, send_mode: send_mode, catch_up: true)
  end

  def seance!(date)
    Recording.compose!(bucket: @activity, creator: @me, parent: @activity.schedule_root!(creator: @me),
                       recordable: ScheduleEntry.new(starts_at: Time.zone.local(date.year, date.month, date.day, 9),
                                                     ends_at: Time.zone.local(date.year, date.month, date.day, 17)),
                       title: "Journée")
  end

  def start!
    @activity.update_columns(workflow_started_at: Time.current)
    Academio::WorkflowRunner.new(@activity.reload).run!
  end

  def read(id = @list.id)
    get "/api/v1/my/academy/sessions/#{id}/workflow"
    assert_response :success
    JSON.parse(response.body)["academy_session_workflow"]
  end

  test "avant le lancement : les étapes du type, rien ne part, l'onglet Workflow mène à la v2" do
    step = step!("Infos pratiques", anchor: "first_day", offset: -7)
    email!(step, "Infos pratiques")
    step.actions.create!(kind: "task", title: "Réserver la salle", assignee_role: "coordination")

    w = read
    assert_nil w["lance_le"]
    assert_equal false, w["lecture"]
    assert_equal [ "Infos pratiques" ], w["etapes"].map { |e| e["titre"] }
    assert_equal "1 email · 1 tâche", w["etapes"].first["cree"]
    assert_empty w["phases"]
    assert_equal 0, @activity.workflow_runs.count, "lire l'onglet ne lance rien"
    assert_equal "Concepteur·rice de forêts comestibles", w.dig("type", "nom")
    assert_equal "/app/academy/types/#{@type.id}/workflow", w.dig("type", "workflow_url")
    tab = w.dig("entete", "onglets").find { |o| o["cle"] == "workflow" }
    assert_equal "/app/academy/sessions/#{@list.id}/workflow", tab["url"]
    assert_equal "/app/academy/sessions/#{@list.id}/settings", w.dig("entete", "reglages"), "Réglages est en v2 (#48)"
    assert_equal %w[coordination trainers communication administration], w["roles"].map { |r| r["cle"] }
    assert_includes w["personnes"].map { |p| p["id"] }, @me.id
    assert(w["verifications"].all? { |v| v.key?("libelle") && [ true, false ].include?(v["ok"]) })
  end

  test "lancé : les échéances par phase, libellés v1, gestes possibles" do
    email!(step!("Infos", anchor: "first_day", offset: -7), "Infos pratiques")
    step!("Préparer", anchor: "created", phase: "prepare").actions.create!(kind: "task", title: "Choisir le lieu", assignee_role: "coordination")
    seance!(Date.current + 30)
    start!

    w = read
    assert_equal Date.current.iso8601, w["lance_le"]
    assert_equal %w[prepare before], w["phases"].map { |p| p["cle"] }
    assert_equal "Préparer", w["phases"].first["libelle"]
    email = w["phases"].last["echeances"].sole
    assert_equal "Infos pratiques", email["titre"]
    assert_equal "Email", email["genre_libelle"]
    assert_equal "À venir", email["statut_libelle"]
    assert_equal "À : Participant·es inscrit·es", email["detail"]
    assert_match(/ · 9h\z/, email["quand"])
    assert_equal({ "envoyer" => nil, "decaler" => true, "passer" => true, "retablir" => false }, email["gestes"])
    task = w["phases"].first["echeances"].sole
    assert_equal "Tâche", task["genre_libelle"]
    assert_equal "À faire", task["statut_libelle"]
    assert task["tache_id"], "la tâche créée s'ouvre"
  end

  test "un email à relire : aperçu nettoyé avec le prénom d'exemple, et « Envoyer » par la porte existante" do
    email!(step!("Équipe", anchor: "first_day", offset: -7), "Détails pour l'équipe", send_mode: "review", recipients: %w[coordination])
    seance!(Date.current + 10)
    start!
    run = @activity.workflow_runs.sole
    travel_to(run.due_at + 1.minute) do
      Academio::WorkflowRunner.new(@activity.reload).run!
      e = read["phases"].sole["echeances"].sole
      assert_equal "review", e["statut"]
      assert_equal "send", e.dig("gestes", "envoyer")
      assert_equal "Détails pour l'équipe", e.dig("apercu", "sujet")
      assert_includes e.dig("apercu", "corps_html"), "Bonjour Camille"
      assert_not_includes e.dig("apercu", "corps_html"), "<script"

      post "/api/v1/participant_lists/#{@list.id}/workflow/runs/#{run.id}/deliver", headers: ORIGIN
      assert_response :success
    end
    assert run.reload.done?
  end

  test "une session fermée, un autre hub, une liste qui n'est pas Academy : 404" do
    Current.set(session: nil, user: @other_one) { closed_setup! }
    [ @closed_list, @list_elsewhere, @circle_list ].each do |l|
      get "/api/v1/my/academy/sessions/#{l.id}/workflow"
      assert_response :not_found
    end
  end

  def closed_setup!
    closed = Project.create!(hub: @hub, name: "Fermée", kind: "academy", academy_status: "confirmed", registration_mode: "closed",
                             creator: @other_one, access: "invite_only", training_type: @type)
    closed.project_memberships.create!(user: @other_one)
    @closed_list = closed.install_tool!(kind: "participant_list", name: "P", creator: @other_one).root_recording
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", academy_status: "confirmed",
                               registration_mode: "closed", creator: @other_one, access: "invite_only")
    elsewhere.project_memberships.create!(user: @other_one)
    @list_elsewhere = elsewhere.install_tool!(kind: "participant_list", name: "P", creator: @other_one).root_recording
    circle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @other_one)
    circle.project_memberships.create!(user: @other_one)
    circle.project_memberships.create!(user: @me)
    @circle_list = circle.install_tool!(kind: "participant_list", name: "P", creator: @other_one).root_recording
  end

  test "aucun grant academio n'est demandé, mais un outil éteint dans le hub ferme l'onglet" do
    assert_not InterfaceGrant.exists?(user: @me, hub: @hub, interface: "academio")
    read
    @hub.update!(disabled_tools: [ "participant_list" ])
    get "/api/v1/my/academy/sessions/#{@list.id}/workflow"
    assert_response :not_found
  end
end
