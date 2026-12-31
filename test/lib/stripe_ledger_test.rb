require "test_helper"

# StripeLedger — écriture comptable automatique du flux Stripe : paiement confirmé →
# transaction BRUTE + recette rapprochée sur le compte « Stripe » ; payout → virement
# interne écarté ; remboursement → à rapprocher ; frais → dépense mensuelle rapprochée.
class StripeLedgerTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@example.com")
    @participant = Participant.create!(contact: contact, status: "registered", source: "manual")
  end

  test "un Payment Stripe payé écrit la transaction brute + la recette rapprochée" do
    payment = @participant.payments.create!(amount_cents: 35000, status: "pending",
      stripe_payment_intent_id: "pi_ledger1")

    assert_difference -> { Revenue.count } => 1, -> { Transaction.count } => 1 do
      payment.mark_paid!
    end

    account = @hub.cash_accounts.find_by!(name: "Stripe")
    tx = account.transactions.order(:id).last
    assert_equal 35000, tx.amount_cents # BRUT, pas net de frais
    assert_equal "matched", tx.status
    assert_includes tx.memo, "[stripe-payment:#{payment.id}]"

    revenue = tx.reconciled_document
    assert_kind_of Revenue, revenue
    assert_equal 35000, revenue.total_incl_vat_cents
    assert_equal "received", revenue.status
    assert_equal "Formations", revenue.category
    assert_equal @participant.contact, revenue.contact # la liste des recettes nomme la personne
    assert_equal 0, revenue.contribution_cents
  end

  test "a registration takes the VAT rate of its session, VAT included" do
    session = projects_session(vat_rate: 21)
    payment = register(session).payments.create!(amount_cents: 12_500, status: "pending", stripe_payment_intent_id: "pi_vat21")
    payment.mark_paid!

    revenue = Revenue.order(:id).last
    assert_equal "21", revenue.vat_rate
    assert_equal [ 10_331, 2_169, 12_500 ], [ revenue.amount_excl_vat_cents, revenue.vat_cents, revenue.total_incl_vat_cents ]
    assert_equal 12_500, revenue.reconciled_transactions.sum(:amount_cents)
    # Saved again, the paid total does not move by a cent.
    revenue.update!(notes: "Relue")
    assert_equal 12_500, revenue.reload.total_incl_vat_cents
  end

  test "a session at 0 %, or at a rate the hub does not offer, stays exempt" do
    [ 0, 5.5 ].each_with_index do |rate, i|
      payment = register(projects_session(vat_rate: rate)).payments.create!(amount_cents: 12_500, status: "pending", stripe_payment_intent_id: "pi_vat_x#{i}")
      assert_difference("Revenue.count") { payment.mark_paid! }
      revenue = Revenue.order(:id).last
      assert_equal [ "exempt", 12_500, 0 ], [ revenue.vat_rate, revenue.amount_excl_vat_cents, revenue.vat_cents ]
    end
  end

  test "rejeu idempotent : le même Payment ne produit qu'une écriture" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "pending",
      stripe_payment_intent_id: "pi_ledger2")
    payment.mark_paid!
    assert_no_difference -> { Revenue.count }, -> { Transaction.count } do
      StripeLedger.record_payment!(payment)
    end
  end

  test "un paiement non-Stripe (encodage admin sans intent) n'écrit rien" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "pending")
    assert_no_difference -> { Transaction.count } do
      payment.mark_paid! # pas de stripe_payment_intent_id
    end
  end

  test "payout = transaction négative écartée (virement interne), idempotent" do
    StripeLedger.account_for(@hub) # fixe le hub par défaut
    assert_difference -> { Transaction.count } => 1 do
      StripeLedger.record_payout!(payout_id: "po_1", balance_cents: -34965, date: Date.new(2026, 7, 1))
      StripeLedger.record_payout!(payout_id: "po_1", balance_cents: -34965, date: Date.new(2026, 7, 1))
    end
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal(-34965, tx.amount_cents)
    assert_equal "ignored", tx.status
  end

  # Vu en prod le 31/08/2026 : le solde Stripe était passé sous zéro après des
  # remboursements, Stripe a PRÉLEVÉ 276 € sur Triodos. L'ancien code l'écrivait
  # −276 € : 552 € d'écart sur le miroir.
  test "un payout inverse (Stripe prélève Triodos) garde son signe positif" do
    StripeLedger.account_for(@hub)
    StripeLedger.record_payout!(payout_id: "po_inverse", balance_cents: 27_600, date: Date.new(2026, 8, 31))
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal 27_600, tx.amount_cents
    assert_equal "ignored", tx.status
    assert_match "renflouer", tx.memo
  end

  test "une recharge du solde (topup) = virement interne entrant écarté, idempotent" do
    StripeLedger.account_for(@hub)
    assert_difference -> { Transaction.count } => 1 do
      2.times { StripeLedger.record_topup!(topup_id: "tu_1", amount_cents: 98_000, date: Date.new(2026, 8, 31), description: "SEMISTO.ORG ACADEMY") }
    end
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal 98_000, tx.amount_cents
    assert_equal "ignored", tx.status
    assert_includes tx.memo, "[stripe-topup:tu_1]"
  end

  test "remboursement = transaction négative à rapprocher (décision humaine)" do
    StripeLedger.account_for(@hub)
    StripeLedger.record_refund!(charge_id: "ch_1", amount_cents: 12600, date: Date.new(2026, 7, 2))
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal(-12600, tx.amount_cents)
    assert_equal "unmatched", tx.status
    assert_nil tx.reconciled_document_id
  end

  test "frais mensuels = dépense « Stripe processing fees » payée + transaction rapprochée" do
    StripeLedger.account_for(@hub)
    assert_difference -> { Expense.count } => 1 do
      StripeLedger.record_monthly_fees!("2026-06", 1234)
      StripeLedger.record_monthly_fees!("2026-06", 1234) # idempotent
    end
    expense = Expense.order(:id).last
    assert_equal "Stripe processing fees 2026-06", expense.name
    assert_equal 1234, expense.total_incl_vat_cents
    assert_equal "paid", expense.status
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal(-1234, tx.amount_cents)
    assert_equal expense, tx.reconciled_document
  end

  test "l'échec du ledger ne bloque jamais la confirmation du paiement" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "pending",
      stripe_payment_intent_id: "pi_ledger3")
    original = StripeLedger.method(:record_payment!)
    StripeLedger.define_singleton_method(:record_payment!) { |*| raise "boom" }
    begin
      assert payment.mark_paid!
      assert payment.reload.paid?
    ensure
      StripeLedger.define_singleton_method(:record_payment!, original)
    end
  end

  # 2026-10-21 — toute recette Stripe a son contact : une cotisation aussi.
  def paid_membership_fee!(email:, name:, intent:)
    member = Member.create!(email: email, name: name, locale: "fr")
    enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.current.end_of_year,
      amount_cents: 6000, source: "paid_online", status: "pending")
    payment = Payment.create!(payable: fee, amount_cents: 6000, status: "pending", kind: "full",
      stripe_payment_intent_id: intent)
    payment.mark_paid!
    [ member, StripeLedger.account_for(@hub).transactions.order(:id).last ]
  end

  test "cotisation d'un inconnu : la recette crée et porte le contact, le mouvement nomme le membre" do
    member, tx = nil
    assert_difference -> { @hub.contacts.count } => 1 do
      member, tx = paid_membership_fee!(email: "Nouvelle@Example.com", name: "Anne Nouvelle", intent: "pi_cotis1")
    end
    contact = tx.reconciled_document.contact
    assert_equal [ "Anne", "Nouvelle", "nouvelle@example.com" ], [ contact.first_name, contact.last_name, contact.email ]
    assert_equal member, contact.member
    assert_equal "Anne Nouvelle", tx.counterpart # plus « Stripe »
    assert_equal 6000, tx.reconciled_document.contribution_cents # tout au fonctionnement de l'ASBL
  end

  test "cotisation : le contact existant est retrouvé par une adresse secondaire du membre" do
    existing = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Durand", email: "paul@exemple.org")
    member = Member.create!(email: "paul.perso@example.com", name: "Paul Durand", locale: "fr")
    member.secondary_emails.create!(email: "paul@exemple.org", confirmed_at: Time.current)
    enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.current.end_of_year,
      amount_cents: 6000, source: "paid_online", status: "pending")
    assert_no_difference -> { @hub.contacts.count } do
      Payment.create!(payable: fee, amount_cents: 6000, status: "pending", kind: "full", stripe_payment_intent_id: "pi_cotis2").mark_paid!
    end
    assert_equal existing, Revenue.order(:id).last.contact
  end

  test "inscription dont le contact est d'un autre hub : on retrouve ou crée la personne dans le hub de la recette" do
    other = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Léa", last_name: "Ailleurs", email: "lea.ailleurs@example.com")
    payment = Payment.new(participant: Participant.new(contact: other), payable: nil)
    contact = StripeLedger.payer_contact(payment, @hub)
    assert_equal @hub, contact.hub
    assert_equal "lea.ailleurs@example.com", contact.email
    assert_equal contact, StripeLedger.payer_contact(payment, @hub) # retrouvé, pas recréé
  end

  private

  def projects_session(vat_rate:)
    Project.create!(hub: @hub, name: "Session #{SecureRandom.hex(3)}", kind: "academy", creator: users(:one), vat_rate: vat_rate)
  end

  def register(session)
    list = session.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe-#{SecureRandom.hex(3)}@exemple.org")
    Recording.compose!(bucket: session, creator: users(:one), parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
  end
end
