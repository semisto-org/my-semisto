require "test_helper"

# LA CONTRIBUTION AU POT COMMUN (2026-10-07), de bout en bout : la sous-page
# « Bilan » d'une formation (estimation, clôture, réouverture), la lentille
# Academy, Réglages › Pôles, Finances › Qui fait vivre quoi — et l'API, qui
# appelle les MÊMES méthodes derrière les MÊMES gardes.
class PotCommunTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @member = users(:two) # simple membre, sans grant
    @hub.ensure_default_poles!
    @academy = @hub.poles.find_by!(canonical_key: "academy")
    @rule = @hub.contribution_rules.create!(pole: @academy, rate_percent: 50, effective_from: Date.new(2026, 10, 8))

    @activity = Project.create!(hub: @hub, name: "Forêt-jardin d'automne", kind: "academy", creator: @admin,
                                access: "invite_only", starts_on: Date.new(2026, 11, 14))
    [ @admin, @member ].each { |u| @activity.project_memberships.create!(user: u) }
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    tarif = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
                               recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 60_000),
                               title: "Plein tarif").recordable
    contact = @hub.contacts.create!(kind: "person", first_name: "Ada", last_name: "Martin", email: "ada@example.com")
    pa = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
                            recordable: Participant.new(contact: contact, status: "confirmed", source: "manual",
                                                        participant_category: tarif), title: "Ada").recordable
    pa.payments.create!(amount_cents: 60_000, status: "paid", kind: "full", paid_at: Time.zone.local(2026, 11, 1, 10))
    @hub.expenses.create!(name: "Formateur", amount_excl_vat_euros: "200", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 15), project: @activity)
    # net = 600 − 200 = 400 € → 200 € au pot commun, 200 € au pot Academy.
  end

  # ── La sous-page « Bilan » ──────────────────────────────────────────────────

  test "un bilan ouvert montre l'estimation ; un membre sans grant ne voit pas de bouton et ne peut pas clôturer" do
    connecte!(@member)
    get participant_list_finances_path(@list)
    assert_response :success
    assert_select "[data-testid=training-finances-contribution][data-status=open]" do
      assert_select "[data-testid=contribution-net]", text: /400/
      assert_select "[data-testid=contribution-common-pot]", text: /200/
      assert_select "[data-testid=contribution-pole-pot]", text: /200/
      assert_select "[data-testid=contribution-close]", 0
      assert_select "[data-testid=contribution-who]"
    end

    post participant_list_finance_closing_path(@list)
    assert_redirected_to participant_list_finances_path(@list)
    assert_nil @activity.reload.contribution_closing
  end

  test "l'admin clôture, le montant est figé, puis rouvre" do
    connecte!(@admin)
    get participant_list_finances_path(@list)
    assert_select "form[data-turbo-confirm*='200,00 € au pot commun'] [data-testid=contribution-close]"

    post participant_list_finance_closing_path(@list)
    assert_redirected_to participant_list_finances_path(@list)
    closing = @activity.reload.contribution_closing
    assert_equal [ 40_000, 20_000, 20_000, @admin ], [ closing.net_cents, closing.common_pot_cents, closing.pole_pot_cents, closing.closed_by ]

    # Une dépense saisie APRÈS la clôture : le partage ne bouge pas, l'écart s'affiche.
    @hub.expenses.create!(name: "Collation", amount_excl_vat_euros: "50", vat_rate: "0", payment_type: "cash",
                          status: "paid", project: @activity)
    follow_redirect!
    assert_select "[data-testid=training-finances-contribution][data-status=closed]" do
      assert_select "[data-testid=contribution-common-pot]", text: /200/
      assert_select "[data-testid=contribution-drift]", text: /50/
      assert_select "[data-testid=contribution-reopen]"
    end

    delete participant_list_finance_closing_path(@list)
    assert_nil @activity.reload.contribution_closing
  end

  test "une activité antérieure à la règle n'a pas de section" do
    @activity.update!(starts_on: Date.new(2026, 9, 1))
    connecte!(@admin)
    get participant_list_finances_path(@list)
    assert_select "[data-testid=training-finances-contribution]", 0
  end

  # ── Lentille Academy, Réglages, Finances ────────────────────────────────────

  test "la lentille Academy résume le pot commun et l'annonce par activité" do
    InterfaceGrant.create!(user: @admin, hub: @hub, interface: "academio", granted_by: @admin)
    connecte!(@admin)
    get academio_finances_path
    assert_response :success
    assert_select "[data-testid=finances-contribution-summary]", text: /200,00/
    assert_select "[data-testid=activity-contribution]", text: /≈/
  end

  test "Réglages › Pôles : poser une règle, refuser de retirer celle qui a servi" do
    connecte!(@admin)
    get hub_settings_poles_path
    assert_select "[data-testid=contribution-rule]", text: /50 % au pot commun/

    design = @hub.poles.find_by!(canonical_key: "design_lab")
    post hub_settings_pole_contribution_rules_path(design), params: { contribution_rule: { rate_percent: 15, effective_from: "2027-01-01" } }
    assert_redirected_to hub_settings_poles_path
    assert_equal 15, design.contribution_rules.sole.rate_percent

    PoleContribution.for(@activity, net_cents: 40_000).close!(by: @admin)
    delete hub_settings_pole_contribution_rule_path(@academy, @rule)
    assert ContributionRule.exists?(@rule.id), "une règle qui a servi une clôture reste"

    connecte!(@member)
    post hub_settings_pole_contribution_rules_path(design), params: { contribution_rule: { rate_percent: 99, effective_from: "2027-06-01" } }
    assert_equal 1, design.contribution_rules.count, "un simple membre ne pose pas de règle"
  end

  test "Finances › Qui fait vivre quoi : les pots" do
    financio_grant!(@member)
    connecte!(@member)
    get "/api/v1/my/finances/poles", as: :json
    assert_equal false, JSON.parse(response.body).dig("finances_poles", "pots", "any")

    PoleContribution.for(@activity, net_cents: 40_000).close!(by: @admin)
    get "/api/v1/my/finances/poles", as: :json
    pots = JSON.parse(response.body).dig("finances_poles", "pots", "items")
    assert_match(/200/, pots.find { _1["kind"] == "common" }["value"])
    assert_match(/Academy/, pots.find { _1["kind"] == "pole" }["label"])
  end

  # ── L'API ───────────────────────────────────────────────────────────────────

  test "API : finances.contribution, clôture et réouverture derrière les gardes de l'écran" do
    InterfaceGrant.create!(user: @admin, hub: @hub, interface: "academio", granted_by: @admin)
    InterfaceGrant.create!(user: @member, hub: @hub, interface: "academio", granted_by: @admin)
    admin = jeton(@admin, %w[projecto academio])
    membre = jeton(@member, %w[projecto academio])

    get "/api/v1/academio/activities/#{@activity.id}", headers: admin
    assert_equal({ "status" => "open", "common_pot_cents" => 20_000, "rate_percent" => 50 },
                 json.dig("activity", "finances", "contribution").slice("status", "common_pot_cents", "rate_percent"))

    post "/api/v1/academio/activities/#{@activity.id}/closing", headers: membre # grant academio : il peut clôturer
    assert_response :created
    assert_equal "closed", json.dig("finances", "contribution", "status")

    post "/api/v1/academio/activities/#{@activity.id}/closing", headers: admin
    assert_response :conflict

    delete "/api/v1/academio/activities/#{@activity.id}/closing", headers: membre
    assert_response :forbidden
    assert @activity.reload.contribution_closing

    delete "/api/v1/academio/activities/#{@activity.id}/closing", headers: admin
    assert_response :success
    assert_nil @activity.reload.contribution_closing
  end

  test "API : les règles d'un pôle (GET /poles, POST/DELETE réglages) et les pots (scope financio)" do
    admin = jeton(@admin, %w[projecto financio])
    get "/api/v1/poles", headers: admin
    academy = json["poles"].find { |p| p["canonical_key"] == "academy" }
    assert_equal [ 50 ], academy["contribution_rules"].map { |r| r["rate_percent"] }

    post "/api/v1/hub_settings/poles/#{@academy.id}/contribution_rules", params: { rate_percent: 40, effective_from: "2027-09-01" }, headers: admin
    assert_response :created
    nouvelle = json.dig("contribution_rule", "id")
    post "/api/v1/hub_settings/poles/#{@academy.id}/contribution_rules", params: { rate_percent: 140, effective_from: "2028-01-01" }, headers: admin
    assert_response :unprocessable_content
    delete "/api/v1/hub_settings/poles/#{@academy.id}/contribution_rules/#{nouvelle}", headers: admin
    assert_response :no_content

    post "/api/v1/hub_settings/poles/#{@academy.id}/contribution_rules", params: { rate_percent: 10, effective_from: "2028-01-01" },
         headers: jeton(@member, %w[projecto])
    assert_response :forbidden

    financio_grant!(@admin)
    PoleContribution.for(@activity, net_cents: 40_000).close!(by: @admin)
    get "/api/v1/financio/pots", headers: admin
    assert_response :success
    assert_equal 20_000, json.dig("pots", "common_pot_cents")
    assert_equal [ [ "Academy", 20_000 ] ], json.dig("pots", "pole_pots").map { |p| [ p["pole"], p["cents"] ] }

    get "/api/v1/financio/pots", headers: jeton(@member, %w[projecto])
    assert_response :forbidden

    get "/api/v1/openapi", headers: admin
    %w[/academio/activities/{activity_id}/closing /financio/pots /hub_settings/poles/{pole_id}/contribution_rules].each do |chemin|
      assert json["paths"].key?(chemin), "#{chemin} absent de l'OpenAPI servi"
    end
  end

  private

  def connecte!(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def jeton(user, scopes)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "pot-#{SecureRandom.hex(3)}", scopes: scopes).raw_token}" }
  end

  def json = JSON.parse(response.body)
end
