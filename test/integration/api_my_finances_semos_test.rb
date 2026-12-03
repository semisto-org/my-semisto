require "test_helper"

# v2 (F5) : « Les Semos » de la lentille Finances par l'API de l'écran
# (`/api/v1/my/finances/semos`), et la relecture par l'écran (le cookie de
# session, même origine) : valider, écarter avec un mot. Même garde que la v1
# (le droit `financio` dans ce hub). Personnes fictives.
class ApiMyFinancesSemosTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  URL = "/api/v1/my/finances/semos".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 16, 9, 0)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @reviewer = users(:two)
    sign_in_as @reviewer
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def json = JSON.parse(response.body)
  def page = json["finances_semos"]

  def open_semos_with_a_flag!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
    project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    Current.set(user: nil, session: nil) do
      Recording.compose!(bucket: project, creator: users(:one), parent: nil, title: "temps",
                         recordable: Timesheet.new(user: users(:one), hours: 14, billable: false, worked_on: Date.new(2026, 10, 14)))
    end
    Semos::Control.run!(on: Date.current)
    SemosFlag.sole
  end

  test "sans le droit financio : 403" do
    get URL, as: :json
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end

  test "Semos pas encore ouverts : l'écran le dit" do
    financio_grant!(@reviewer)
    get URL, as: :json
    assert_response :success
    assert_equal false, page["open"]
    assert_equal I18n.t("financio.semos.show.not_open"), page["not_open"]
    assert_nil page["kpis"]
  end

  test "ouverts : les chiffres, le registre, la ligne à relire, les mois ; puis valider par l'écran" do
    flag = open_semos_with_a_flag!
    financio_grant!(@reviewer)
    get URL, as: :json
    assert page["open"]
    assert_equal "semos", page["frame"]["nav"].find { _1["current"] }["key"]
    assert_equal %w[circulation pot ratio floor], page["kpis"].map { _1["key"] }
    assert page.dig("chain", "ok")
    row = page.dig("flags", "to_review").sole
    assert_equal [ flag.id, "Jardin de l'école · 14 octobre 2026 · 14 h" ], row.values_at("id", "line")
    assert_equal [ "octobre 2026" ], page.dig("months", "rows").map { _1["month"] }, "depuis l'ouverture"
    assert page.dig("months", "total", "label").present?

    patch "/api/v1/financio/semos/flags/#{flag.id}/clear", headers: ORIGIN, as: :json
    assert_response :success
    get URL, as: :json
    assert_empty page.dig("flags", "to_review")
    assert page.dig("flags", "reviewed").sole["cleared"]
  end

  test "écarter sans mot : un refus de la forme de toute l'API" do
    flag = open_semos_with_a_flag!
    financio_grant!(@reviewer)
    patch "/api/v1/financio/semos/flags/#{flag.id}/reject", params: { note: " " }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "note_required", json.dig("error", "code")
    patch "/api/v1/financio/semos/flags/#{flag.id}/reject", params: { note: "On en parle" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "rejected", flag.reload.status
  end
end
