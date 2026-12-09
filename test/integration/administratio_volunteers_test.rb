require "test_helper"

# Audit comptable (priorité 8) — l'écran Volontaires (liste nominative, barème,
# export CSV), le plafond légal dans les réglages du hub, et l'API. Un membre
# ne voit que sa propre ligne.
class AdministratioVolunteersTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two)
    [ @admin, @member ].each { |u| InterfaceGrant.create!(user: u, interface: "administratio", hub: @hub) }
    Membership.find_by!(user: @admin, hub: @hub).update!(role: "admin")
    @year = Date.current.year
    [ [ @admin, 2_100 ], [ @member, 50 ] ].each do |user, km|
      claim = @hub.mileage_claims.create!(user: user, kilometers: km, period: "x")
      claim.update_columns(status: "paid", paid_on: Date.new(@year, 2, 1))
    end
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "l'écran, l'export et le cloisonnement" do
    enter @admin
    get administratio_volunteers_path
    assert_response :success
    assert_select "[data-testid=volunteers-bareme]"
    assert_select "[data-testid=volunteer-row]", 2
    assert_select "[data-testid=volunteer-over-km]", 1

    get administratio_volunteers_path(format: :csv)
    assert_response :success
    assert_equal 3, response.body.lines.size

    enter @member
    get administratio_volunteers_path
    assert_select "[data-testid=volunteer-row]", 1
  end

  test "le plafond légal dans les réglages de fiscalité" do
    enter @admin
    @hub.update!(mileage_rate_cents: 99)
    get "/api/v1/my/hub/settings/simple"
    taxes = response.parsed_body["hub_simple_settings"]["taxes"]
    assert taxes["mileage_ceiling"].present?
    assert_equal true, taxes["above_ceiling"], "au-dessus du plafond légal, l'écran le dit"
  end

  test "l'API" do
    token = ApiToken.create!(user: @admin, hub: @hub, name: "vol", scopes: %w[administratio])
    get api_v1_administratio_volunteers_path, params: { year: @year }, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    body = response.parsed_body["volunteers"]
    assert_equal 2, body["rows"].size
    assert_equal 2_000, body.dig("bareme", "km_cumul_max")
    assert(body["rows"].any? { |r| r["over_km"] })
  end

  test "enregistrer et retirer un forfait depuis l'écran ; refusé au-delà du barème" do
    enter @admin
    post administratio_volunteer_allowances_path, params: { volunteer_allowance: { volunteer_name: "Luc Exemple", on: Date.new(@year, 3, 1),
                                                                                    days: 1, amount_euros: "40,00", purpose: "Plantation" } }
    allowance = @hub.volunteer_allowances.last
    assert_equal 40_00, allowance.amount_cents
    follow_redirect!
    assert_select "[data-testid=volunteer-row]", 3
    # 2026-11-01 : le retrait vit dans le détail de la personne (panneau latéral).
    get administratio_volunteer_person_path(key: allowance.person_key), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=allowance-delete]", 1

    post administratio_volunteer_allowances_path, params: { volunteer_allowance: { volunteer_name: "Luc Exemple", on: Date.new(@year, 3, 2),
                                                                                    days: 1, amount_euros: "99" } }
    assert_match "plafond journalier", flash[:alert]

    delete administratio_volunteer_allowance_path(allowance)
    assert_not VolunteerAllowance.exists?(allowance.id)

    enter @member
    post administratio_volunteer_allowances_path, params: { volunteer_allowance: { volunteer_name: "X", on: Date.new(@year, 3, 1), amount_euros: "10" } }
    assert_equal 0, @hub.volunteer_allowances.count
  end

  test "l'API des forfaits" do
    token = ApiToken.create!(user: @admin, hub: @hub, name: "vol", scopes: %w[administratio])
    headers = { "Authorization" => "Bearer #{token.raw_token}" }
    post api_v1_administratio_volunteer_allowances_path, params: { volunteer_name: "Luc", on: Date.new(@year, 3, 1), amount_cents: 30_00 }, headers: headers, as: :json
    assert_response :created
    id = response.parsed_body.dig("volunteer_allowance", "id")
    post api_v1_administratio_volunteer_allowances_path, params: { volunteer_name: "Luc", on: Date.new(@year, 3, 1), amount_cents: 90_00 }, headers: headers, as: :json
    assert_response :unprocessable_content
    get api_v1_administratio_volunteer_allowances_path, params: { year: @year }, headers: headers
    assert_equal 1, response.parsed_body["volunteer_allowances"].size
    delete api_v1_administratio_volunteer_allowance_path(id), headers: headers
    assert_response :no_content
  end
end
