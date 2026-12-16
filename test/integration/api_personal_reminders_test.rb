require "test_helper"

# 2026-10-27 — les rappels personnels de « Mes tâches » par jeton : le même post-it
# que l'écran, borné au porteur et au hub du jeton.
class ApiPersonalRemindersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @auth = entetes(@user)
  end

  def entetes(user)
    jeton = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    { "Authorization" => "Bearer #{jeton.raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "créer, lister, cocher, supprimer un rappel" do
    post "/api/v1/my/reminders", params: { personal_reminder: { title: "Rappeler le notaire", due_on: "2026-11-02" } },
                                 headers: @auth, as: :json
    assert_response :created
    id = json.dig("personal_reminder", "id")
    rappel = PersonalReminder.find(id)
    assert_equal [ @user, @hub, Date.new(2026, 11, 2) ], [ rappel.user, rappel.hub, rappel.due_on ]

    get "/api/v1/my/reminders", headers: @auth
    assert_equal [ "Rappeler le notaire" ], json["personal_reminders"].map { |r| r["title"] }

    patch "/api/v1/my/reminders/#{id}", params: { personal_reminder: { completed: true } }, headers: @auth, as: :json
    assert_response :success
    assert rappel.reload.completed?
    get "/api/v1/my/reminders", headers: @auth
    assert_empty json["personal_reminders"]
    get "/api/v1/my/reminders", params: { status: "completed" }, headers: @auth
    assert_equal [ id ], json["personal_reminders"].map { |r| r["id"] }

    delete "/api/v1/my/reminders/#{id}", headers: @auth
    assert_response :no_content
    assert_not PersonalReminder.exists?(id)
  end

  test "le rappel d'un autre répond 404, et un titre vide 422" do
    sien = PersonalReminder.create!(user: @autre, hub: @hub, title: "Le sien")
    get "/api/v1/my/reminders/#{sien.id}", headers: @auth
    assert_response :not_found
    patch "/api/v1/my/reminders/#{sien.id}", params: { personal_reminder: { completed: true } }, headers: @auth, as: :json
    assert_response :not_found
    assert_not sien.reload.completed?

    post "/api/v1/my/reminders", params: { personal_reminder: { title: " " } }, headers: @auth, as: :json
    assert_response :unprocessable_content
  end

  def envoi(user: @user, octets: "plan du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: "plan.txt", byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "text/plain")
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  # 2026-12-16 (Weekly Academy) — un rappel porte des détails, fichiers compris.
  test "les détails d'un rappel : écrits, relus avec leurs fichiers, vidés" do
    rappel = PersonalReminder.create!(user: @user, hub: @hub, title: "Appeler la pépinière")
    corps = %(<p>Demander les <strong>prix</strong> des greffons.</p><action-text-attachment signed-id="#{envoi}"></action-text-attachment>)
    patch "/api/v1/my/reminders/#{rappel.id}", params: { personal_reminder: { notes: corps } }, headers: @auth, as: :json
    assert_response :success
    assert_includes json.dig("personal_reminder", "notes_html"), "<strong>prix</strong>"
    source = json.dig("personal_reminder", "notes_source_html")
    assert_match(/action-text-attachment[^>]+sgid=/, source)
    assert_equal 1, rappel.reload.notes.body.attachments.size
    assert_equal "Demander les prix des greffons. [plan.txt]", rappel.notes_excerpt

    # Le fichier gardé par son sgid reste ; le texte change.
    patch "/api/v1/my/reminders/#{rappel.id}", params: { personal_reminder: { notes: source.sub("prix", "tarifs") } }, headers: @auth, as: :json
    assert_response :success
    assert_equal 1, rappel.reload.notes.body.attachments.size
    assert_includes rappel.notes.to_plain_text, "tarifs"

    # La liste de « Mes tâches » montre le début des détails.
    get "/api/v1/my/tasks", headers: @auth
    ligne = json.dig("my_tasks", "rappels").find { |r| r["id"] == rappel.id }
    assert_match(/\ADemander les tarifs/, ligne["notes_excerpt"])

    patch "/api/v1/my/reminders/#{rappel.id}", params: { personal_reminder: { notes: "" } }, headers: @auth, as: :json
    assert_response :success
    assert_nil json.dig("personal_reminder", "notes_html")
    assert_nil rappel.reload.notes_excerpt
  end

  test "un fichier réservé par quelqu'un d'autre ne s'attache pas aux détails" do
    rappel = PersonalReminder.create!(user: @user, hub: @hub, title: "Le mien")
    patch "/api/v1/my/reminders/#{rappel.id}",
          params: { personal_reminder: { notes: %(<action-text-attachment signed-id="#{envoi(user: @autre)}"></action-text-attachment>) } },
          headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_not rappel.reload.notes?
  end
end
