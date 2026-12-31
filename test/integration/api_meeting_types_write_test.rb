require "test_helper"

# 2026-11-27 (Michael) — les types de réunion se créent, se renomment et se
# suppriment par l'API comme dans les Réglages du hub : admins du hub seulement.
class ApiMeetingTypesWriteTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = { "Authorization" => "Bearer #{ApiToken.create!(user: users(:one), hub: @hub, name: "cli-admin").raw_token}" }
    @membre = { "Authorization" => "Bearer #{ApiToken.create!(user: users(:two), hub: @hub, name: "cli-membre").raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "un admin crée, renomme et supprime un type ; les événements restent" do
    post "/api/v1/meeting_types", headers: @admin, params: { meeting_type: { name: "Comité", description: "mensuel" } }, as: :json
    assert_response :created
    id = json.dig("meeting_type", "id")
    assert_equal "Comité", @hub.meeting_types.find(id).name

    patch "/api/v1/meeting_types/#{id}", headers: @admin, params: { meeting_type: { name: "Comité de gestion" } }, as: :json
    assert_response :success
    assert_equal "Comité de gestion", json.dig("meeting_type", "name")

    entry = ScheduleEntry.create!(starts_at: 3.days.from_now, meeting_type_id: id)
    delete "/api/v1/meeting_types/#{id}", headers: @admin
    assert_response :no_content
    assert_nil entry.reload.meeting_type_id
    assert_not MeetingType.exists?(id)
  end

  test "un nom déjà pris (sans casse) est refusé" do
    @hub.meeting_types.create!(name: "Semisto Day")
    assert_no_difference -> { MeetingType.count } do
      post "/api/v1/meeting_types", headers: @admin, params: { meeting_type: { name: "semisto day" } }, as: :json
    end
    assert_response :unprocessable_content
  end

  test "un membre non admin est refusé (403)" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    post "/api/v1/meeting_types", headers: @membre, params: { meeting_type: { name: "X" } }, as: :json
    assert_response :forbidden
    patch "/api/v1/meeting_types/#{type.id}", headers: @membre, params: { meeting_type: { name: "Y" } }, as: :json
    assert_response :forbidden
    delete "/api/v1/meeting_types/#{type.id}", headers: @membre
    assert_response :forbidden
    assert_equal "Semisto Day", type.reload.name
  end

  test "un type d'un autre hub est introuvable, même pour un admin" do
    intruder = hubs(:catalunya).meeting_types.create!(name: "Mañana")
    delete "/api/v1/meeting_types/#{intruder.id}", headers: @admin
    assert_response :not_found
    assert MeetingType.exists?(intruder.id)
  end
end
