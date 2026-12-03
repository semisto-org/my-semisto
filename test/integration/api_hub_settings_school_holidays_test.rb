require "test_helper"

# v2 : les « Congés scolaires » du hub en React. Ce que lit l'écran
# (`GET /api/v1/hub_settings/school_holidays`) et ce qu'il écrit (poser une
# période, retirer une période entière), comme `/hub_settings/school_holidays` :
# admins du hub courant seulement, et rien d'un autre hub.
class ApiHubSettingsSchoolHolidaysTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 2, 10)
    @hub = hubs(:wallonie)
    connecter users(:one)
  end

  teardown { travel_back }

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire = JSON.parse(response.body)["conges_scolaires"]

  test "les périodes : à venir la plus proche d'abord, passées la plus récente d'abord, le résumé" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: Date.new(2026, 12, 21), ends_on: Date.new(2027, 1, 3), label: "Vacances d'hiver")
    TrainingHoliday.create_period!(hub: @hub, starts_on: Date.new(2027, 2, 15), ends_on: nil, label: nil)
    TrainingHoliday.create_period!(hub: @hub, starts_on: Date.new(2026, 10, 19), ends_on: Date.new(2026, 10, 30), label: "Toussaint")
    TrainingHoliday.create_period!(hub: @hub, starts_on: Date.new(2026, 7, 1), ends_on: Date.new(2026, 7, 2), label: "Été")
    TrainingHoliday.create_period!(hub: hubs(:catalunya), starts_on: Date.new(2026, 12, 24), ends_on: nil, label: "Nadal")

    get "/api/v1/hub_settings/school_holidays"
    assert_response :success
    c = lire
    hiver = c["a_venir"].first
    assert_equal({ "du" => "2026-12-21", "au" => "2027-01-03", "libelle" => "Vacances d'hiver", "jours" => 14, "jours_libelle" => "14 jours" },
                 hiver.except("id"))
    assert_equal @hub.training_holidays.find_by!(date: Date.new(2026, 12, 21)).id, hiver["id"], "l'id du premier jour"
    assert_equal [ "2027-02-15" ], c["a_venir"].drop(1).map { |p| p["du"] }
    assert_nil c["a_venir"].last["libelle"]
    assert_equal "1 jour", c["a_venir"].last["jours_libelle"]
    assert_equal [ "Toussaint", "Été" ], c["passees"].map { |p| p["libelle"] }
    assert_equal "4 périodes · 29 jours", c["resume"], "rien d'un autre hub"
    assert_equal "/app/hub/settings", c.dig("liens", "parametres")
  end

  test "sans congé : listes vides, pas de résumé" do
    get "/api/v1/hub_settings/school_holidays"
    assert_equal({ "a_venir" => [], "passees" => [], "resume" => nil }, lire.except("liens"))
  end

  test "poser une période, avec la session de l'écran ; fin vide = un jour ; fin avant début refusée" do
    post "/api/v1/hub_settings/school_holidays", params: { starts_on: "2027-04-05", ends_on: "2027-04-10", label: "Vacances de printemps" },
                                                 headers: ORIGINE, as: :json
    assert_response :created
    assert_equal 6, JSON.parse(response.body)["created_count"]
    post "/api/v1/hub_settings/school_holidays", params: { starts_on: "2027-04-05", ends_on: "2027-04-10", label: "Vacances de printemps" },
                                                 headers: ORIGINE, as: :json
    assert_equal 0, JSON.parse(response.body)["created_count"], "les jours déjà posés restent"
    post "/api/v1/hub_settings/school_holidays", params: { starts_on: "2027-05-14", ends_on: "" }, headers: ORIGINE, as: :json
    assert_equal 1, JSON.parse(response.body)["created_count"]
    post "/api/v1/hub_settings/school_holidays", params: { starts_on: "2027-05-14", ends_on: "2027-05-01" }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_range", JSON.parse(response.body).dig("error", "code")
    post "/api/v1/hub_settings/school_holidays", params: { starts_on: "" }, headers: ORIGINE, as: :json
    assert_equal "invalid_range", JSON.parse(response.body).dig("error", "code")
  end

  test "une période ne dépasse pas 366 jours" do
    assert_no_difference -> { TrainingHoliday.count } do
      post "/api/v1/hub_settings/school_holidays", params: { starts_on: "2027-01-01", ends_on: "2028-01-02" }, headers: ORIGINE, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "invalid_range", JSON.parse(response.body).dig("error", "code")
    post "/api/v1/hub_settings/school_holidays", params: { starts_on: "2027-01-01", ends_on: "2028-01-01" }, headers: ORIGINE, as: :json
    assert_response :created
    assert_equal 366, JSON.parse(response.body)["created_count"], "366 jours, la limite, passent"
  end

  test "retirer une période entière depuis son premier jour" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: Date.new(2027, 4, 5), ends_on: Date.new(2027, 4, 10), label: "Printemps")
    garde = @hub.training_holidays.create!(date: Date.new(2027, 4, 11), label: "Autre")
    premier = @hub.training_holidays.find_by!(date: Date.new(2027, 4, 5))
    delete "/api/v1/hub_settings/school_holidays/#{premier.id}", headers: ORIGINE
    assert_response :success
    assert_equal 6, JSON.parse(response.body)["deleted_count"]
    assert_equal [ garde.id ], @hub.training_holidays.pluck(:id)
  end

  test "un membre non admin est refusé, en lecture comme en écriture" do
    connecter users(:two)
    get "/api/v1/hub_settings/school_holidays"
    assert_response :forbidden
    assert_no_difference -> { TrainingHoliday.count } do
      post "/api/v1/hub_settings/school_holidays", params: { starts_on: "2027-04-05" }, headers: ORIGINE, as: :json
    end
    assert_response :forbidden
  end

  test "isolation : le congé d'un autre hub ne se supprime pas" do
    autre = hubs(:catalunya).training_holidays.create!(date: Date.new(2027, 4, 6), label: "Setmana Santa")
    delete "/api/v1/hub_settings/school_holidays/#{autre.id}", headers: ORIGINE
    assert_response :not_found
    assert TrainingHoliday.exists?(autre.id)
  end
end
