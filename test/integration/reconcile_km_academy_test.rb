require "test_helper"

# Rapprochement étendu (page TVA / Rapprochement) : notes de frais km et
# paiements d'inscription Academy directement depuis un mouvement bancaire.
class ReconcileKmAcademyTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub)
    sign_in_as @admin
    post switch_hub_path(@hub)
    @cash_register = CashAccount.cash_register_for(@hub)
  end

  test "payer et rapprocher une note de frais km depuis un débit" do
    claim = @hub.mileage_claims.create!(user: users(:two), kilometers: 100, period: "04-06/2026")
    claim.update!(status: "approved", decided_by: @admin)
    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: -claim.amount_cents,
      counterpart: "Remboursement KM", source: "manual", status: "unmatched", currency: "EUR")

    get reconcile_panel_administratio_transaction_path(tx)
    assert_response :success
    assert_match "KM-#{claim.sequence_number}", response.body

    post reconcile_km_administratio_transaction_path(tx), params: { claim_id: claim.id }
    assert_redirected_to administratio_reconciliation_path

    claim.reload
    assert claim.paid?
    assert claim.expense.present?
    assert_equal claim.expense, tx.reload.reconciled_document
    assert_equal "matched", tx.status
  end

  test "encaisser et rapprocher un paiement d'inscription Academy depuis un crédit" do
    type = @hub.training_types.create!(name: "Stage #{SecureRandom.hex(2)}", color: "#22C55E")
    act = @hub.projects.create!(name: "Stage greffe", kind: "academy", creator: @admin,
      status: "active", registration_mode: "open", training_type: type)
    list = act.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Odile", last_name: "V", email: "odile@example.com")
    participant = Recording.compose!(bucket: act, creator: @admin, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    payment = participant.payments.create!(amount_cents: 17_000, status: "pending", kind: "full")

    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: 17_000,
      counterpart: "ODILE V", source: "manual", status: "unmatched", currency: "EUR")

    get reconcile_panel_administratio_transaction_path(tx)
    assert_response :success
    assert_match "Encaisser", response.body

    assert_difference "Revenue.count", 1 do
      post reconcile_registration_administratio_transaction_path(tx), params: { payment_id: payment.id }
    end
    assert payment.reload.paid?
    revenue = tx.reload.reconciled_document
    assert_kind_of Revenue, revenue
    assert_equal 17_000, revenue.total_incl_vat_cents # session à 0 % : TTC = HT
    assert_equal act, revenue.project                 # ventilation compta (Financio)
    assert_equal "Formations", revenue.category
    # …mais PAS une seconde fois dans le bilan Academy : le paiement y compte déjà.
    assert revenue.registration_income?
    finances = Academio::ActivityFinancialReport.for(act)
    assert_equal 17_000, finances.registrations_cents
    assert_equal 0, finances.other_revenue_cents
    assert_equal "received", revenue.status
  end

  test "a transfer for a session at 21 %: revenue and project share excluding VAT" do
    session = Project.create!(hub: @hub, name: "Session #{SecureRandom.hex(3)}", kind: "academy", creator: @admin, vat_rate: 21)
    list = session.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe-virement@exemple.org")
    participant = Recording.compose!(bucket: session, creator: @admin, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    payment = participant.payments.create!(amount_cents: 17_000, status: "pending", kind: "full")
    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: 17_000,
      counterpart: "ZOE E", source: "manual", status: "unmatched", currency: "EUR")

    post reconcile_registration_administratio_transaction_path(tx), params: { payment_id: payment.id }

    revenue = tx.reload.reconciled_document
    assert_equal [ "21", 14_050, 2_950, 17_000 ],
      [ revenue.vat_rate, revenue.amount_excl_vat_cents, revenue.vat_cents, revenue.total_incl_vat_cents ]
    assert_equal [ 14_050 ], revenue.allocations.pluck(:amount_cents)
  end

  test "encaisser une inscription sans paiement en attente depuis un virement direct" do
    type = @hub.training_types.create!(name: "Stage #{SecureRandom.hex(2)}", color: "#22C55E")
    act = @hub.projects.create!(name: "Focus sur mon jardin-forêt 03/2027", kind: "academy", creator: @admin,
      status: "active", registration_mode: "open", training_type: type)
    list = act.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    category = ParticipantCategory.add_to!(list, creator: @admin, attributes: { label: "Tarif", price_euros: "980" }).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: "Odile", last_name: "Verbois", email: "odile@exemple.org")
    participant = Recording.compose!(bucket: act, creator: @admin, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form", participant_category: category)).recordable
    participant.payments.create!(amount_cents: 20_000, status: "paid", kind: "deposit")

    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: 78_000, counterpart: "ODILE VERBOIS",
      memo: "Odile Verbois Focus mars 2027", source: "manual", status: "unmatched", currency: "EUR")

    get reconcile_panel_administratio_transaction_path(tx)
    assert_response :success
    assert_match "inscription, 780,00 € dus", response.body

    assert_difference "Revenue.count", 1 do
      post reconcile_registration_administratio_transaction_path(tx), params: { participant_id: participant.id }
    end
    assert_equal "matched", tx.reload.status
    assert_equal 98_000, participant.paid_cents
  end

  test "un paiement d'un autre hub est refusé" do
    other_hub = hubs(:catalunya)
    type = other_hub.training_types.create!(name: "Curs #{SecureRandom.hex(2)}", color: "#22C55E")
    act = other_hub.projects.create!(name: "Curs empelt", kind: "academy", creator: @admin,
      status: "active", registration_mode: "open", training_type: type)
    list = act.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    contact = other_hub.contacts.create!(kind: "person", first_name: "Pau", email: "pau@example.com")
    participant = Recording.compose!(bucket: act, creator: @admin, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    payment = participant.payments.create!(amount_cents: 5_000, status: "pending", kind: "full")

    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: 5_000,
      counterpart: "PAU", source: "manual", status: "unmatched", currency: "EUR")

    post reconcile_registration_administratio_transaction_path(tx), params: { payment_id: payment.id }
    assert_response :not_found
    assert_not payment.reload.paid?
  end

  private

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "password" }
  end
end
