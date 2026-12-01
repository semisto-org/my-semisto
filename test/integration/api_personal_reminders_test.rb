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
end
