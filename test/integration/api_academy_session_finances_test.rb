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
    tarif = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
                               recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 60_000), title: "Plein tarif").recordable
    @ada = inscrire!("Ada", tarif, paid: 60_000)
    @bruno = inscrire!("Bruno", tarif, paid: 20_000)
    @hub.revenues.create!(name: "Subside régional", amount_excl_vat_euros: "100", vat_rate: "0", payment_method: "bank_transfer",
                          status: "received", received_at: Date.new(2026, 11, 2), project: @activity)
    other = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @admin, access: "all_access")
    @hub.expenses.create!(name: "Location de la salle", amount_excl_vat_euros: "600", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 15), category: "Logistique",
                          allocations_attributes: [ { project_id: @activity.id, amount_euros: "200" }, { project_id: other.id, amount_euros: "400" } ])
    # encaissé 800, autres recettes 100, dépenses 200 → net 700 : 350 au pot commun, 350 au pot Academy.
  end

  def inscrire!(prenom, tarif, paid:)
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Exemple", email: "#{prenom.downcase}@exemple.org")
    rec = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
                             recordable: Participant.new(contact: contact, status: "confirmed", source: "manual", participant_category: tarif), title: prenom)
    rec.recordable.payments.create!(amount_cents: paid, status: "paid", kind: "full", paid_at: Time.zone.local(2026, 11, 1, 10))
    rec
  end

  def connecte!(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire
    get "/api/v1/my/academy/sessions/#{@list.id}/finances"
    assert_response :success
    JSON.parse(response.body)["academy_session_finances"]
  end

  def cloturer(figures) = post("/api/v1/participant_lists/#{@list.id}/finance_closing", headers: ORIGIN, params: { figures: figures }, as: :json)
  def body = JSON.parse(response.body)

  test "a member without any grant reads the same figures as the report, tables included" do
    connecte!(@member)
    f = lire
    report = Academio::ActivityFinancialReport.for(@activity)
    assert_equal({ "collected_cents" => 80_000, "pending_cents" => 0, "other_revenue_cents" => 10_000, "expenses_cents" => 20_000,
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
    connecte!(@member)
    cloturer(lire.dig("contribution", "figures"))
    assert_response :forbidden
    assert_nil ContributionClosing.find_by(project_id: @activity.id)
  end

  test "the admin closes what was confirmed, once; a replay is refused; reopening puts it back" do
    connecte!(@admin)
    f = lire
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

    c = lire["contribution"]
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
    connecte!(@admin)
    figures = lire.dig("contribution", "figures")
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
    connecte!(@admin)
    cloturer(lire.dig("contribution", "figures"))
    @hub.expenses.create!(name: "Repas", amount_excl_vat_euros: "50", vat_rate: "0", payment_type: "bank_transfer",
                          status: "paid", invoice_date: Date.new(2026, 11, 16), project: @activity)
    c = lire["contribution"]
    assert_equal [ 70_000, -5_000 ], c.values_at("net_cents", "drift_cents")
  end

  test "only an admin reopens" do
    connecte!(@admin)
    cloturer(lire.dig("contribution", "figures"))
    connecte!(@member)
    delete "/api/v1/participant_lists/#{@list.id}/finance_closing", headers: ORIGIN
    assert_response :forbidden
    assert ContributionClosing.find_by(project_id: @activity.id)
  end

  test "outside the project, or in another hub, it is a 404" do
    outsider = Project.create!(hub: @hub, name: "Fermée", kind: "academy", creator: @admin, access: "invite_only")
    list = outsider.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    connecte!(@member)
    get "/api/v1/my/academy/sessions/#{list.id}/finances"
    assert_response :not_found
    post "/api/v1/participant_lists/#{list.id}/finance_closing", headers: ORIGIN, params: { figures: { net_cents: 0 } }, as: :json
    assert_response :not_found

    other_hub = Hub.where.not(id: @hub.id).first
    far_list = Current.set(user: @admin, hub: other_hub) do
      far = Project.create!(hub: other_hub, name: "Ailleurs", kind: "academy", creator: @admin)
      far.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    end
    connecte!(@admin)
    get "/api/v1/my/academy/sessions/#{far_list.id}/finances"
    assert_response :not_found
  end
end
