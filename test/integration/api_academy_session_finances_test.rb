require "test_helper"

# v2 : l'onglet « Bilan » d'une session (`GET /api/v1/my/academy/sessions/:id/finances`)
# et la clôture (`POST|DELETE /api/v1/participant_lists/:id/finance_closing`),
# jumeaux de l'écran v1 `participant_lists/finances`. Les chiffres sont ceux du
# rapport, jamais recalculés ; la clôture fige ce que la personne a confirmé, et
# rien d'autre.
class ApiAcademySessionFinancesTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @member = users(:two) # simple membre, sans grant
    @hub.ensure_default_poles!
    @academy = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: @academy, rate_percent: 50, effective_from: Date.new(2026, 10, 8))

    @activity = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", creator: @admin,
                                access: "invite_only", starts_on: Date.new(2026, 11, 14))
    [ @admin, @member ].each { |u| @activity.project_memberships.create!(user: u) }
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    rate = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
                               recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 60_000), title: "Plein tarif").recordable
    @ada = register!("Ada", rate, paid: 60_000)
    @bruno = register!("Bruno", rate, paid: 20_000)
    @hub.revenues.create!(name: "Subside régional", amount_excl_vat_euros: "100", vat_rate: "0", payment_method: "bank_transfer",
                          status: "received", received_at: Date.new(2026, 11, 2), project: @activity)
    other = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @admin, access: "all_access")
    @hub.expenses.create!(name: "Location de la salle", amount_excl_vat_euros: "600", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 15), category: "Logistique",
                          allocations_attributes: [ { project_id: @activity.id, amount_euros: "200" }, { project_id: other.id, amount_euros: "400" } ])
    # encaissé 800, autres recettes 100, dépenses 200 → net 700 : 350 au pot commun, 350 au pot Academy.
  end

  def register!(first_name, rate, paid:)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}@exemple.org")
    rec = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
                             recordable: Participant.new(contact: contact, status: "confirmed", source: "manual", participant_category: rate), title: first_name)
    rec.recordable.payments.create!(amount_cents: paid, status: "paid", kind: "full", paid_at: Time.zone.local(2026, 11, 1, 10))
    rec
  end

  def connected!(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def read
    get "/api/v1/my/academy/sessions/#{@list.id}/finances"
    assert_response :success
    JSON.parse(response.body)["academy_session_finances"]
  end

  def cloturer(figures) = post("/api/v1/participant_lists/#{@list.id}/finance_closing", headers: ORIGIN, params: { figures: figures }, as: :json)
  def body = JSON.parse(response.body)

  # 2026-12-24: receipts and expenses are compared excluding VAT.
  test "at 21 %, the net and the common pot rest on receipts excluding VAT" do
    @activity.update!(vat_rate: 21)
    connected!(@member)
    f = read
    assert_equal [ 80_000, 66_116, 10_000, 66_116 + 10_000 - 20_000 ], f["summary"].values_at("collected_cents", "collected_excl_vat_cents", "other_revenue_excl_vat_cents", "net_cents")
    assert_equal 28_058, f.dig("contribution", "pole", "common_pot_cents")
    assert_equal 40_000, f["summary"]["outstanding_cents"], "what people still owe stays VAT included"
  end

  test "a member without any grant reads the same figures as the report, tables included" do
    connected!(@member)
    f = read
    report = Academio::ActivityFinancialReport.for(@activity)
    assert_equal({ "collected_cents" => 80_000, "pending_cents" => 0, "other_revenue_cents" => 10_000,
                   "collected_excl_vat_cents" => 80_000, "other_revenue_excl_vat_cents" => 10_000, "vat_rate" => 0.0, "expenses_cents" => 20_000,
                   "net_cents" => 70_000, "expected_cents" => 120_000, "outstanding_cents" => 40_000, "discounts_cents" => 0 }, f["summary"])
    assert_equal report.net_cents, f.dig("summary", "net_cents")
    assert_equal [ "Bruno EXEMPLE", "Ada EXEMPLE" ], f["registrations"].map { |r| r["name"] }, "unpaid first, as v1"
    assert_equal "/app/academy/sessions/#{@list.id}/registrations/#{@bruno.id}", f["registrations"].first["url"]
    assert_equal [ 40_000, 0 ], f["registrations"].map { |r| r["outstanding_cents"] }
    assert_equal [ [ "Subside régional", 10_000 ] ], f["revenues"].map { |r| [ r["name"], r["amount_cents"] ] }
    assert_equal [ [ "Location de la salle", 20_000, 60_000, "Logistique" ] ], f["expenses"].map { |e| e.values_at("name", "amount_cents", "total_excl_vat_cents", "category") }
    c = f["contribution"]
    assert_equal [ "pole", "open", 70_000, false, false ], c.values_at("kind", "status", "net_cents", "can_close", "can_reopen")
    assert_equal({ "label" => @academy.label, "rate_percent" => 50, "pole_rate_percent" => 50, "common_pot_cents" => 35_000, "pole_pot_cents" => 35_000 }, c["pole"])
    assert_nil f["record_expense_url"], "no Administratif link without its grant"
    assert_equal "/app/academy/sessions/#{@list.id}/finances", f.dig("entete", "onglets").find { |o| o["cle"] == "finances" }["url"]
  end

  test "a member without the right cannot close" do
    connected!(@member)
    cloturer(read.dig("contribution", "figures"))
    assert_response :forbidden
    assert_nil ContributionClosing.find_by(project_id: @activity.id)
  end

  test "the admin closes what was confirmed, once; a replay is refused; reopening puts it back" do
    connected!(@admin)
    f = read
    assert f.dig("contribution", "can_close")
    figures = f.dig("contribution", "figures")
    assert_equal({ "net_cents" => 70_000, "common_pot_cents" => 35_000, "pole_pot_cents" => 35_000 }, figures)

    cloturer(figures)
    assert_response :created
    closing = ContributionClosing.find_by!(project_id: @activity.id)
    assert_equal [ 70_000, 35_000, 35_000 ], [ closing.net_cents, closing.common_pot_cents, closing.pole_pot_cents ]

    cloturer(figures)
    assert_response :conflict
    assert_equal "already_closed", body.dig("error", "code")
    assert_equal 1, ContributionClosing.where(project_id: @activity.id).count

    c = read["contribution"]
    assert_equal [ "closed", Date.current.iso8601, false, true ], c.values_at("status", "closed_on", "can_close", "can_reopen")
    assert_nil c["figures"]

    delete "/api/v1/participant_lists/#{@list.id}/finance_closing", headers: ORIGIN
    assert_response :success
    assert_nil ContributionClosing.find_by(project_id: @activity.id)
    delete "/api/v1/participant_lists/#{@list.id}/finance_closing", headers: ORIGIN
    assert_response :conflict
    assert_equal "not_closed", body.dig("error", "code")
  end

  test "finances that moved since the screen was read are not frozen" do
    connected!(@admin)
    figures = read.dig("contribution", "figures")
    @hub.expenses.create!(name: "Repas", amount_excl_vat_euros: "50", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 16), project: @activity)
    cloturer(figures)
    assert_response :conflict
    assert_equal "figures_changed", body.dig("error", "code")
    assert_equal 65_000, body.dig("error", "figures", "net_cents")
    assert_nil ContributionClosing.find_by(project_id: @activity.id)

    [ nil, {}, { "net_cents" => "beaucoup" } ].each do |bad|
      cloturer(bad)
      assert_response :unprocessable_content, bad.inspect
      assert_equal "figures_required", body.dig("error", "code")
    end
    assert_nil ContributionClosing.find_by(project_id: @activity.id)
  end

  test "a closed finance that moved since says by how much" do
    connected!(@admin)
    cloturer(read.dig("contribution", "figures"))
    @hub.expenses.create!(name: "Repas", amount_excl_vat_euros: "50", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 16), project: @activity)
    c = read["contribution"]
    assert_equal [ 70_000, -5_000 ], c.values_at("net_cents", "drift_cents")
  end

  test "only an admin reopens" do
    connected!(@admin)
    cloturer(read.dig("contribution", "figures"))
    connected!(@member)
    delete "/api/v1/participant_lists/#{@list.id}/finance_closing", headers: ORIGIN
    assert_response :forbidden
    assert ContributionClosing.find_by(project_id: @activity.id)
  end

  test "outside the project, or in another hub, it is a 404" do
    outsider = Project.create!(hub: @hub, name: "Fermée", kind: "academy", creator: @admin, access: "invite_only")
    list = outsider.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    connected!(@member)
    get "/api/v1/my/academy/sessions/#{list.id}/finances"
    assert_response :not_found
    post "/api/v1/participant_lists/#{list.id}/finance_closing", headers: ORIGIN, params: { figures: { net_cents: 0 } }, as: :json
    assert_response :not_found

    other_hub = Hub.where.not(id: @hub.id).first
    far_list = Current.set(user: @admin, hub: other_hub) do
      far = Project.create!(hub: other_hub, name: "Ailleurs", kind: "academy", creator: @admin)
      far.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    end
    connected!(@admin)
    get "/api/v1/my/academy/sessions/#{far_list.id}/finances"
    assert_response :not_found
  end

  test "freezing the contribution is a screen gesture: a Bearer token gets 403 screen_only" do
    token = ApiToken.create!(user: @admin, hub: @hub, name: "cli")
    connected!(@admin)
    figures = read.dig("contribution", "figures")
    post "/api/v1/participant_lists/#{@list.id}/finance_closing", headers: { "Authorization" => "Bearer #{token.raw_token}" }, params: { figures: figures }, as: :json
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    assert_nil ContributionClosing.find_by(project_id: @activity.id)
  end

  # Deux onglets, deux gestes au même instant : chacun a lu le bilan avant que
  # l'autre n'écrive. Le second ne fige rien de plus et ne casse pas en 500.
  test "a concurrent second closing answers 409 already_closed" do
    connected!(@admin)
    figures = read.dig("contribution", "figures")
    report = Academio::ActivityFinancialReport.for(@activity)
    assert_not report.contribution.closed?
    Academio::ActivityFinancialReport.for(@activity).contribution.close!(by: @admin) # l'autre onglet, juste avant
    stub_singleton(Academio::ActivityFinancialReport, :for, ->(*_a, **_k) { report }) { cloturer(figures) }
    assert_response :conflict
    assert_equal "already_closed", body.dig("error", "code")
    assert_equal 1, ContributionClosing.where(project_id: @activity.id).count
  end

  test "a concurrent second reopening answers 409 not_closed" do
    connected!(@admin)
    cloturer(read.dig("contribution", "figures"))
    report = Academio::ActivityFinancialReport.for(@activity)
    assert report.contribution.closed?
    ContributionClosing.where(project_id: @activity.id).delete_all # l'autre onglet, juste avant
    stub_singleton(Academio::ActivityFinancialReport, :for, ->(*_a, **_k) { report }) do
      delete "/api/v1/participant_lists/#{@list.id}/finance_closing", headers: ORIGIN
    end
    assert_response :conflict
    assert_equal "not_closed", body.dig("error", "code")
  end

  test "can_close and can_reopen follow the project's write rule, not the grant alone" do
    c = Academio::ActivityFinancialReport.for(@activity).contribution
    assert AcademySessionFinancesResource.contribution(c, @admin, @hub, true)[:can_close]
    assert_not AcademySessionFinancesResource.contribution(c, @admin, @hub, false)[:can_close], "only reads the project: the POST would be refused"
    c.close!(by: @admin)
    assert_not AcademySessionFinancesResource.contribution(c, @admin, @hub, false)[:can_reopen]
  end
end
