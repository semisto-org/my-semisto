require "test_helper"

# 2026-10-29 — l'écran Échéancier et son API : voir l'exercice d'une structure,
# cocher, dire « sans objet », écarter une obligation, ajouter une échéance propre.
class AdministratioDeadlinesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @semisto = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
    @year = Date.current.year
  end

  def calendrier(structure = @semisto) = AdministrativeCalendar.new(structure, @year)
  def ligne(key, period = "") = calendrier.items.find { |i| i.key == key && i.period.to_s == period }

  # Le calcul des obligations et la franchise sont prouvés par
  # `api_my_administratif_echeancier_test.rb` (les obligations sont celles de la v1).
  # Ici : la page v1 mène à l'écran React, avec la structure et l'exercice.
  test "the v1 screen leads to the React Échéancier, with the structure and the year" do
    get administratio_deadlines_path(structure_id: @semisto.id, year: @year)
    assert_redirected_to "/app/administration/deadlines?fiscal_year=#{@year}&structure_id=#{@semisto.id}"
  end

  test "check, not applicable, reopen" do
    post administratio_deadlines_path, params: { deadline: { structure_id: @semisto.id, key: "client_listing", year: @year, period: "", status: "done", done_on: "#{@year + 1}-03-02" } }
    assert_redirected_to administratio_deadlines_path(structure_id: @semisto.id, year: @year)
    deadline = AdministrativeDeadline.find_by!(structure: @semisto, key: "client_listing", year: @year)
    assert_equal [ "done", Date.new(@year + 1, 3, 2), @user ], [ deadline.status, deadline.done_on, deadline.done_by ]
    assert_equal :done, ligne("client_listing").state

    # Le même geste reprend la ligne au lieu d'en créer une seconde.
    post administratio_deadlines_path, params: { deadline: { structure_id: @semisto.id, key: "client_listing", year: @year, period: "", status: "not_applicable" } }
    assert_equal "not_applicable", deadline.reload.status
    assert_nil deadline.done_on
    assert_equal 1, AdministrativeDeadline.where(structure: @semisto, key: "client_listing").count

    delete administratio_deadline_path(deadline)
    assert_not AdministrativeDeadline.exists?(deadline.id)
    assert_includes %i[todo soon late], ligne("client_listing").state
  end

  test "an obligation excluded for the structure leaves every year, and comes back" do
    post administratio_deadlines_path, params: { deadline: { structure_id: @semisto.id, key: "patrimony_tax", year: 0, period: "", status: "not_applicable", return_year: @year } }
    assert_redirected_to administratio_deadlines_path(structure_id: @semisto.id, year: @year)
    assert_nil ligne("patrimony_tax")
    exclusion = AdministrativeDeadline.find_by!(structure: @semisto, key: "patrimony_tax", year: 0)
    delete administratio_deadline_path(exclusion, deadline: { return_year: @year })
    assert ligne("patrimony_tax")
  end

  test "a custom deadline is added, checked and deleted" do
    post administratio_deadlines_path, params: { deadline: { structure_id: @semisto.id, key: "custom", year: @year, title: "Statuts modifiés au greffe", due_on: "#{@year}-12-15" } }
    custom = AdministrativeDeadline.custom.last
    assert_equal "todo", custom.status
    assert_equal "Statuts modifiés au greffe", calendrier.items.find(&:custom?).title

    patch administratio_deadline_path(custom), params: { deadline: { status: "done" } }
    assert_equal [ "done", Date.current ], [ custom.reload.status, custom.done_on ]
    delete administratio_deadline_path(custom)
    assert_not AdministrativeDeadline.exists?(custom.id)

    post administratio_deadlines_path, params: { deadline: { structure_id: @semisto.id, key: "custom", year: @year, title: "" } }
    assert_redirected_to administratio_deadlines_path(structure_id: @semisto.id, year: @year)
    assert flash[:alert].present?
  end

  test "the old page stays served on ?ancienne=1, for the lens probes" do
    get administratio_deadlines_path(structure_id: @semisto.id, year: @year, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=deadline-row][data-key=vat_return]", 4
  end

  test "another hub's structure or deadline is out of reach" do
    other = structures(:catalunya_default)
    post administratio_deadlines_path, params: { deadline: { structure_id: other.id, key: "client_listing", year: @year, status: "done" } }
    assert_response :not_found
    foreign = AdministrativeDeadline.create!(hub: hubs(:catalunya), structure: other, key: "client_listing", year: @year)
    delete administratio_deadline_path(foreign)
    assert_response :not_found
    assert AdministrativeDeadline.exists?(foreign.id)
  end

  test "the API reads the calendar and sets states like the screen" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "echeancier-#{SecureRandom.hex(3)}", scopes: %w[administratio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    get "/api/v1/administratio/deadlines", params: { structure_id: @yggdrasil.id, year: @year }, headers: auth
    assert_response :success
    body = response.parsed_body
    assert_equal false, body["vat_liable"]
    assert_empty body["deadlines"].select { |d| d["key"] == "vat_return" }

    post "/api/v1/administratio/deadlines", params: { structure_id: @semisto.id, key: "client_listing", year: @year, status: "done" }, headers: auth, as: :json
    assert_response :created
    id = response.parsed_body["id"]
    get "/api/v1/administratio/deadlines", params: { structure_id: @semisto.id, year: @year }, headers: auth
    listing = response.parsed_body["deadlines"].find { |d| d["key"] == "client_listing" }
    assert_equal [ "done", "manual", id ], listing.values_at("state", "source", "deadline_id")

    patch "/api/v1/administratio/deadlines/#{id}", params: { status: "not_applicable" }, headers: auth, as: :json
    assert_equal "not_applicable", response.parsed_body["status"]
    post "/api/v1/administratio/deadlines", params: { structure_id: @semisto.id, key: "nope", year: @year, status: "done" }, headers: auth, as: :json
    assert_response :unprocessable_content
    delete "/api/v1/administratio/deadlines/#{id}", headers: auth
    assert_response :no_content

    get "/api/v1/openapi", headers: auth
    assert response.parsed_body.dig("paths", "/administratio/deadlines", "get")
  end
end
