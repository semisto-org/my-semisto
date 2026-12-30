require "test_helper"

# 2026-11-27 (Michael) — les Réglages du hub sont le SEUL endroit où un type de
# réunion se crée, se renomme ou se supprime. Admins seulement, isolation stricte.
class HubSettingsMeetingTypesTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
  end

  def connecter(user, hub = @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  test "un admin crée un type depuis la liste" do
    connecter @admin
    get hub_settings_meeting_types_path
    assert_redirected_to "/app/hub/settings/meeting-types" # l'écran React porte le formulaire d'ajout

    assert_difference -> { @hub.meeting_types.count }, 1 do
      post hub_settings_meeting_types_path, params: { meeting_type: { name: "  Comité  ", description: "mensuel" } }
    end
    assert_redirected_to hub_settings_meeting_types_path
    assert_equal "mensuel", @hub.meeting_types.find_by!(name: "Comité").description
  end

  test "un nom déjà pris, sans casse, revient avec son message" do
    @hub.meeting_types.create!(name: "Semisto Day")
    connecter @admin
    assert_no_difference -> { MeetingType.count } do
      post hub_settings_meeting_types_path, params: { meeting_type: { name: "semisto DAY" } }
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=meeting-type-errors]"
  end

  test "renommer garde le nom enregistré en titre quand il est refusé" do
    type = @hub.meeting_types.create!(name: "Design Morning")
    @hub.meeting_types.create!(name: "Semisto Day")
    connecter @admin

    get hub_settings_meeting_type_path(type, rename: 1)
    assert_redirected_to "/app/hub/settings/meeting-types" # le renommage se fait dans la carte du type, en React

    patch hub_settings_meeting_type_path(type), params: { meeting_type: { name: "Semisto Day" } }
    assert_response :unprocessable_content
    assert_select "[data-testid=meeting-type-admin-title]", text: "Design Morning"

    patch hub_settings_meeting_type_path(type), params: { meeting_type: { name: "Matinée design" } }
    assert_redirected_to hub_settings_meeting_type_path(type)
    assert_equal "Matinée design", type.reload.name
  end

  test "supprimer garde les réunions, qui perdent leur type" do
    type = @hub.meeting_types.create!(name: "Comité")
    entry = ScheduleEntry.create!(starts_at: 3.days.from_now, meeting_type: type)
    connecter @admin
    get "/api/v1/my/hub/settings/meeting-types"
    row = JSON.parse(response.body)["hub_reglages_types_reunion"]["types"].find { |t| t["id"] == type.id }
    assert_equal 1, row["reunions"], "l'écran dit combien de réunions portent le type"

    delete hub_settings_meeting_type_path(type)
    assert_redirected_to hub_settings_meeting_types_path
    assert_not MeetingType.exists?(type.id)
    assert ScheduleEntry.exists?(entry.id)
    assert_nil entry.reload.meeting_type_id
  end

  test "un membre non admin ne crée, ne renomme ni ne supprime rien" do
    type = @hub.meeting_types.create!(name: "Comité")
    connecter @membre
    assert_no_difference -> { MeetingType.count } do
      post hub_settings_meeting_types_path, params: { meeting_type: { name: "X" } }
      delete hub_settings_meeting_type_path(type)
    end
    patch hub_settings_meeting_type_path(type), params: { meeting_type: { name: "Piraté" } }
    assert_equal "Comité", type.reload.name
  end

  test "un type d'un autre hub est un 404" do
    intruder = hubs(:catalunya).meeting_types.create!(name: "Mañana")
    connecter @admin
    delete hub_settings_meeting_type_path(intruder)
    assert_response :not_found
    assert MeetingType.exists?(intruder.id)
  end
end
