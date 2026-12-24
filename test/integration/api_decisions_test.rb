require "test_helper"

# The register across meetings, and sorting the open tasks, by the API.
class ApiDecisionsTest < ActionDispatch::IntegrationTest
  setup do
    @one = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Conseil")
    @pole = @hub.poles.first || @hub.poles.create!(label: "Academy")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @one, access: "all_access", pole: @pole)
    @project.install_tool!(kind: "todoset", name: "Tâches", creator: @one)
    @closed = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @one, access: "invite_only")
    @old = edition(@project, 20.days.ago)
    @new = edition(@project, 1.day.ago)
    @old.update!(minutes: "<h2>Décisions</h2><ul><li>Le marché de Noël est annulé</li></ul>")
    @tokens = [ @one, @two ].to_h { |u| [ u, ApiToken.create!(user: u, hub: @hub, name: "cli") ] }
  end

  def edition(project, at)
    schedule = project.tools.find_by(kind: "schedule")&.root_recording || project.install_tool!(kind: "schedule", name: "Agenda", creator: @one).root_recording
    Recording.compose!(bucket: project, creator: @one, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: at, meeting_type: @type), title: "Conseil").recordable
  end

  def call(verb, path, user: @one, **params)
    public_send(verb, "/api/v1#{path}", params: params.presence, headers: { "Authorization" => "Bearer #{@tokens[user].raw_token}" }, as: (:json unless verb == :get))
    response.body.present? ? JSON.parse(response.body) : nil
  end

  def register(...) = call(:get, "/decisions", ...)["decisions"]

  test "one register, newest first, then a line of the minutes becomes a record, replaced" do
    recorded = @new.register_decisions.create!(subject: "Marché de Noël", outcome: "Relancé en 2027", created_by: @one)
    assert_equal [ "Marché de Noël", "Le marché de Noël est annulé" ], register.map { |d| d["subject"] }
    line = register.last
    assert_nil line["id"]
    assert_equal [ @pole.id, "Conseil", true ], line.values_at("pole_id", "meeting_type", "can_write")
    assert_equal 1, register(q: "relance").size

    call(:post, "/recordings/#{line['recording_id']}/meeting_decisions", subject: "Vente de décembre arrêtée",
         minutes_line: line["minutes_line"], owner_id: @two.id, superseded_by_id: recorded.id)
    assert_response :created
    after = register.last
    assert_equal 2, register.size
    assert_equal [ "Vente de décembre arrêtée", @two.display_name ], after.values_at("subject", "owner")
    assert_equal({ "id" => recorded.id, "subject" => "Marché de Noël" }, after["superseded_by"])

    call(:patch, "/recordings/#{line['recording_id']}/meeting_decisions/#{after['id']}", dismissed: true)
    assert_response :success
    assert_equal 1, register.size
  end

  test "a meeting out of reach gives neither its decisions nor a replacement" do
    hidden = edition(@closed, 2.days.ago).register_decisions.create!(subject: "Secret", created_by: @one)
    own = @new.register_decisions.create!(subject: "Ouverte", created_by: @one, superseded_by: hidden)
    seen = register(user: @two)
    assert_not_includes seen.map { |d| d["subject"] }, "Secret"
    assert_equal({ "id" => nil, "subject" => nil }, seen.first["superseded_by"])
    other = @new.register_decisions.create!(subject: "Autre", created_by: @one)
    call(:patch, "/recordings/#{@new.recording.id}/meeting_decisions/#{other.id}", user: @two, superseded_by_id: hidden.id)
    assert_response :not_found
    assert own.persisted?
  end

  test "sorting the open tasks: done, dropped, undone, handed over" do
    today = edition(@project, 2.hours.from_now)
    task = @old.meeting_actions.create!(body: "Appeler la commune", created_by: @one, owner: @one)
    base = "/recordings/#{today.recording.id}/last_time"
    open_tasks = -> { call(:get, base)["last_time"]["open_tasks"] }
    assert_equal [ task.id, @old.recording.id ], open_tasks.call.sole.values_at("id", "since_recording_id")

    %w[settle abandon].each do |gesture|
      call(:post, "#{base}/#{gesture}/#{task.id}")
      assert_response :success
      assert_empty open_tasks.call
      call(:post, "#{base}/#{gesture}/#{task.id}")
      assert_response :conflict
      call(:delete, "#{base}/#{gesture}/#{task.id}")
      assert_equal 1, open_tasks.call.size
    end

    call(:post, "#{base}/carry/#{task.id}", assignee_id: @two.id)
    assert_response :created
    assert open_tasks.call.sole["carried"]
    assert_equal [ @two.id ], today.meeting_actions.sole.assignee_ids

    page = call(:get, "/my/meetings/#{today.recording.id}")
    assert_response :success
    row = page["meeting"]["last_time"]["open_tasks"].sole
    assert row["kept"]
    assert_equal "/app/meetings/#{@old.recording.id}", row["since"]["url"]
    assert_match(/il y a/, row["age_label"])
  end
end
