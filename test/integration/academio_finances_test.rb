require "test_helper"

# Academio — bilan financier : rentabilité par activité et par type. Recettes =
# inscriptions encaissées + recettes Administratio rattachées ; dépenses = dépenses
# Administratio rattachées à l'activité (pont Academio ↔ Administratio via project_id).
class AcademioFinancesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @type = @hub.training_types.create!(name: "Stage")
    @activity = Project.create!(hub: @hub, name: "Forêt-jardin", kind: "academy",
      academy_status: "confirmed", registration_mode: "open", creator: @user, training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@example.com")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    @participant.payments.create!(amount_cents: 10_000, status: "paid", kind: "full")     # 100 € encaissés
    @participant.payments.create!(amount_cents: 2_000, status: "pending", kind: "balance") # 20 € en attente

    # Écritures Administratio rattachées à l'activité.
    @hub.expenses.create!(name: "Location salle", amount_excl_vat_euros: "40", vat_rate: "0",
      payment_type: "bank_transfer", status: "paid", project: @activity)
    @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "30", vat_rate: "0",
      payment_method: "bank_transfer", status: "received", project: @activity)
  end

  test "le bilan agrège recettes, dépenses et solde net par activité" do
    get academio_finances_path
    assert_response :success
    assert_select "[data-testid=academio-subtab-finances][aria-current=page]"
    assert_select "[data-testid=finances-by-activity]"
    assert_select "[data-testid=activity-finance-row]", 1
    # Solde net = 100 (inscriptions) + 30 (subside) − 40 (dépense) = 90 €
    assert_select "[data-testid=net-total]", text: /90/
  end

  test "le bilan groupe par type d'activité" do
    get academio_finances_path
    assert_select "[data-testid=finances-by-type]"
    assert_select "[data-testid=type-row]", 1
    assert_match "Stage", response.body
  end

  test "le service calcule les bons montants" do
    report = Academio::FinancialReport.new(@hub)
    row = report.rows.find { |r| r[:activity] == @activity }
    assert_equal 10_000, row[:inscriptions_cents]
    assert_equal 2_000, row[:pending_cents]
    assert_equal 3_000, row[:other_revenue_cents]
    assert_equal 4_000, row[:expenses_cents]
    assert_equal 9_000, row[:net_cents]
  end

  test "une recette d'inscriptions n'est pas comptée une seconde fois en autres recettes" do
    # Ex. facture legacy ou « 13 inscriptions via Punchpass » : les paiements
    # comptent déjà ces inscriptions — la recette reste ventilée pour la compta.
    @hub.revenues.create!(name: "Inscriptions Punchpass", amount_excl_vat_euros: "100", vat_rate: "0",
      payment_method: "bank_transfer", status: "received", project: @activity, registration_income: true)
    row = Academio::FinancialReport.new(@hub).rows.find { |r| r[:activity] == @activity }
    assert_equal 10_000, row[:inscriptions_cents]
    assert_equal 3_000, row[:other_revenue_cents]
    assert_equal 9_000, row[:net_cents]
    assert_equal 2, RevenueAllocation.where(project_id: @activity.id).count
  end

  test "isolation hub : les écritures d'un autre hub n'entrent pas dans le bilan" do
    other = hubs(:catalunya)
    other_act = Project.create!(hub: other, name: "SECRET", kind: "academy", academy_status: "confirmed", registration_mode: "closed", creator: users(:one))
    other.expenses.create!(name: "X", amount_excl_vat_euros: "999", vat_rate: "0", payment_type: "bank_transfer", project: other_act)
    report = Academio::FinancialReport.new(@hub)
    assert_nil report.rows.find { |r| r[:activity] == other_act }
  end

  test "une dépense Administratio peut être rattachée à une activité" do
    post administratio_expenses_path, params: { expense: {
      name: "Matériel atelier", amount_excl_vat_euros: "50", vat_rate: "0",
      payment_type: "bank_transfer", status: "processing", project_id: @activity.id
    } }
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    assert_equal @activity.id, @hub.expenses.order(:id).last.project_id
  end
end
