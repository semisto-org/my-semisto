require "test_helper"

# 2026-10-27 — les rappels personnels de « Mes tâches » par jeton : le même post-it
# que l'écran, borné au porteur et au hub du jeton.
class ApiPersonalRemindersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @auth = request_headers(@user)
  end

  def request_headers(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "créer, lister, cocher, supprimer un rappel" do
    post "/api/v1/my/reminders", params: { personal_reminder: { title: "Rappeler le notaire", due_on: "2026-11-02" } },
                                 headers: @auth, as: :json
    assert_response :created
    id = json.dig("personal_reminder", "id")
    reminder = PersonalReminder.find(id)
    assert_equal [ @user, @hub, Date.new(2026, 11, 2) ], [ reminder.user, reminder.hub, reminder.due_on ]

    get "/api/v1/my/reminders", headers: @auth
    assert_equal [ "Rappeler le notaire" ], json["personal_reminders"].map { |r| r["title"] }

    patch "/api/v1/my/reminders/#{id}", params: { personal_reminder: { completed: true } }, headers: @auth, as: :json
    assert_response :success
    assert reminder.reload.completed?
    get "/api/v1/my/reminders", headers: @auth
    assert_empty json["personal_reminders"]
    get "/api/v1/my/reminders", params: { status: "completed" }, headers: @auth
    assert_equal [ id ], json["personal_reminders"].map { |r| r["id"] }

    delete "/api/v1/my/reminders/#{id}", headers: @auth
    assert_response :no_content
    assert_not PersonalReminder.exists?(id)
  end

  test "le rappel d'un autre répond 404, et un titre vide 422" do
    own = PersonalReminder.create!(user: @other_one, hub: @hub, title: "Le sien")
    get "/api/v1/my/reminders/#{own.id}", headers: @auth
    assert_response :not_found
    patch "/api/v1/my/reminders/#{own.id}", params: { personal_reminder: { completed: true } }, headers: @auth, as: :json
    assert_response :not_found
    assert_not own.reload.completed?

    post "/api/v1/my/reminders", params: { personal_reminder: { title: " " } }, headers: @auth, as: :json
    assert_response :unprocessable_content
  end

  def sending(user: @user, bytes: "plan du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: "plan.txt", byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "text/plain")
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  # 2026-12-16 (Weekly Academy) — un rappel porte des détails, fichiers compris.
  test "les détails d'un rappel : écrits, relus avec leurs fichiers, vidés" do
    reminder = PersonalReminder.create!(user: @user, hub: @hub, title: "Appeler la pépinière")
    body = %(<p>Demander les <strong>prix</strong> des greffons.</p><action-text-attachment signed-id="#{sending}"></action-text-attachment>)
    patch "/api/v1/my/reminders/#{reminder.id}", params: { personal_reminder: { notes: body } }, headers: @auth, as: :json
    assert_response :success
    assert_includes json.dig("personal_reminder", "notes_html"), "<strong>prix</strong>"
    source = json.dig("personal_reminder", "notes_source_html")
    assert_match(/action-text-attachment[^>]+sgid=/, source)
    assert_equal 1, reminder.reload.notes.body.attachments.size
    assert_equal "Demander les prix des greffons. [plan.txt]", reminder.notes_excerpt

    # Le fichier gardé par son sgid reste ; le texte change.
    patch "/api/v1/my/reminders/#{reminder.id}", params: { personal_reminder: { notes: source.sub("prix", "tarifs") } }, headers: @auth, as: :json
    assert_response :success
    assert_equal 1, reminder.reload.notes.body.attachments.size
    assert_includes reminder.notes.to_plain_text, "tarifs"

    # La liste de « Mes tâches » montre le début des détails.
    get "/api/v1/my/tasks", headers: @auth
    row = json.dig("my_tasks", "reminders").find { |r| r["id"] == reminder.id }
    assert_match(/\ADemander les tarifs/, row["notes_excerpt"])

    patch "/api/v1/my/reminders/#{reminder.id}", params: { personal_reminder: { notes: "" } }, headers: @auth, as: :json
    assert_response :success
    assert_nil json.dig("personal_reminder", "notes_html")
    assert_nil reminder.reload.notes_excerpt
  end

  test "un fichier réservé par quelqu'un d'autre ne s'attache pas aux détails" do
    reminder = PersonalReminder.create!(user: @user, hub: @hub, title: "Le mien")
    patch "/api/v1/my/reminders/#{reminder.id}",
          params: { personal_reminder: { notes: %(<action-text-attachment signed-id="#{sending(user: @other_one)}"></action-text-attachment>) } },
          headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_not reminder.reload.notes?
  end
end
