require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# « Créer une tâche depuis l'email » and « Ranger une pièce jointe » (Michael, 2026-12-23).
class MailTasksAndFilesTest < ActionDispatch::IntegrationTest
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @colleague, @me = users(:one), users(:two)
    [ @me, @colleague ].each do |user|
      grant_mail(user)
      member = user.member || user.create_member!(first_name: user.first_name, last_name: user.last_name, email: user.email_address)
      user.update!(member: member)
      MemberEnrollment.find_or_create_by!(member: member, hub: @hub)
    end
    @library = Library.ensure_for!(@hub, creator: @me).tap { |l| l.ensure_todoset!(@me) }.reload
    @garden = project("Jardin des Tilleuls")
    @closed = project("Fermé", access: "invite_only")
    @mailbox = create_mailbox
    @gmail.deliver(thread: "t1", subject: "Une <b>cour</b> à planter", attachments: [ { filename: "plan.pdf" }, { filename: "photo.jpg", type: "image/jpeg" } ])
    Mailboxes::HistorySync.new(@mailbox.reload).call
    @conversation = @mailbox.conversations.sole
    enter @me
  end

  def project(name, access: "all_access")
    @hub.projects.create!(name: name, kind: "circle", creator: @colleague, access: access).tap do |p|
      %w[todoset vault].each { |kind| p.tools.find_by(kind: kind) || p.install_tool!(kind: kind, name: kind, creator: @colleague) }
    end
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")
  def read(path, **params) = get("/api/v1/mail#{path}", params: params).then { json }
  def write(path, **params) = post("/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def create(**params) = write("/conversations/#{@conversation.id}/tasks", **{ title: "Rappeler l'école", place: "project:#{@garden.id}" }.merge(params))
  def tasks = read("/conversations/#{@conversation.id}")["tasks"]

  test "a task goes to a project, given to someone, and leads back to the conversation" do
    assert_includes read("/task-places")["places"], { "value" => "project:#{@garden.id}", "name" => "Jardin des Tilleuls", "kind" => "project" }
    people = read("/task-people", place: "project:#{@garden.id}")["people"].pluck("id")
    assert_includes people, @colleague.id
    create(due_on: "2027-01-15", assignee_id: @colleague.id)
    assert_response :created
    todo = Todo.last
    assert_equal [ [ @colleague ], Date.new(2027, 1, 15), @garden ], [ todo.assignees.to_a, todo.due_on, todo.recording.bucket ]
    assert_includes todo.notes.body.to_html, "/ouvrir/mail/#{@conversation.id}"
    assert_includes todo.notes.body.to_html, "Une &lt;b&gt;cour&lt;/b&gt; à planter"
    assert_equal [ [ "Rappeler l'école", false, "Jardin des Tilleuls", "/app/projects/#{@garden.id}/todos/#{todo.recording.id}" ] ], tasks.map { |t| t.values_at("title", "done", "place", "url") }
    todo.update!(completed: true)
    assert_equal [ true ], tasks.pluck("done")
  end

  test "a task may wait for someone to take it" do
    create(assignee_id: nil)
    assert_response :created
    assert_empty Todo.last.assignees
  end

  test "a reminder is mine alone" do
    create(place: "mine")
    assert_response :created
    assert_equal [ @me, "Rappeler l'école" ], [ PersonalReminder.last.user, PersonalReminder.last.title ]
    assert_equal 1, tasks.size
    assert_equal [], read("/task-people", place: "mine")["people"]
    enter @colleague
    assert_equal [], tasks
  end

  test "a task may join a list of the collective" do
    list = Recording.compose!(bucket: @library, creator: @me, parent: @library.todoset_recording, recordable: Todolist.new, title: "Accueil")
    assert_includes read("/task-places")["places"], { "value" => "list:#{list.id}", "name" => "Accueil", "kind" => "collective" }
    create(place: "list:#{list.id}", assignee_id: @me.id)
    assert_response :created
    assert_equal list.id, Todo.last.recording.parent_id
    assert_equal "/app/tasks/todos/#{Todo.last.recording.id}", tasks.first["url"]
  end

  test "a place or a person made up is refused, and nothing is created" do
    assert_no_difference [ "Todo.count", "PersonalReminder.count", "MailTask.count" ] do
      [ "project:#{@closed.id}", "project:0", "list:#{@garden.tools.find_by(kind: 'todoset').root_recording_id}", "ailleurs", nil ].each do |place|
        create(place: place)
        assert_equal "place_refused", code, place.inspect
      end
      stranger = User.create!(first_name: "Zoé", last_name: "Ailleurs", email_address: "zoe@exemple.org", password: "motdepasse-long")
      create(assignee_id: stranger.id)
      assert_equal "not_a_member", code
      create(title: " ")
      assert_equal "title_missing", code
    end
  end

  test "a file is copied to a folder of the Bibliothèque or to a project" do
    folder = Recording.compose!(bucket: @library, creator: @me, parent: @library.root_recording, recordable: Vault.new, title: "Plans")
    places = read("/filing-places")["places"]
    assert_includes places, { "value" => "folder:#{@library.root_recording_id}", "name" => nil, "kind" => "library" }
    assert_includes places, { "value" => "folder:#{folder.id}", "name" => "Plans", "kind" => "library" }
    assert_not_includes places.pluck("name"), "Fermé"
    file = MailAttachment.find_by!(filename: "plan.pdf")
    [ [ "folder:#{folder.id}", folder ], [ "project:#{@garden.id}", @garden.tools.find_by(kind: "vault").root_recording ] ].each do |place, parent|
      write("/attachments/#{file.id}/file", place: place)
      assert_response :created
      copy = Recording.find(json.dig("file", "id"))
      assert_equal [ parent, "plan.pdf", "bytes of att-2" ], [ copy.parent, copy.title, copy.recordable.file.download ]
    end
  end

  test "a closed project, a folder kept from me or a file that is gone" do
    file = MailAttachment.find_by!(filename: "plan.pdf")
    group = @hub.groups.create!(name: "Trésorerie")
    kept = Recording.compose!(bucket: @library, creator: @me, parent: @library.root_recording, recordable: Vault.new, title: "Privé")
    VaultGroupGrant.create!(recording: kept, group: group)
    assert_no_difference "Upload.count" do
      write("/attachments/#{file.id}/file", place: "project:#{@closed.id}")
      assert_equal "place_refused", code
      write("/attachments/#{file.id}/file", place: "folder:#{kept.id}")
      assert_response :not_found
      @gmail.purge(file.mail_message.gmail_id)
      write("/attachments/#{file.id}/file", place: "project:#{@garden.id}")
      assert_equal "attachment_gone", code
    end
  end

  test "without the Mail lens, nothing" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "mail").destroy_all
    [ -> { create }, -> { read("/task-places") }, -> { read("/filing-places") }, -> { write("/attachments/#{MailAttachment.first.id}/file", place: "x") } ].each do |ask|
      ask.call
      assert_response :forbidden
    end
  end
end
