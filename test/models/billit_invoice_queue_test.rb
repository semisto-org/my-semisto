require "test_helper"

# La file « à traiter » des factures (ventes et achats) : chaque facture attend
# un geste humain, créer la pièce ou la rattacher à une pièce existante. Les
# montants de la facture font foi (#374) ; une saisie manuelle n'est jamais
# dupliquée, elle est proposée au rattachement.
#
# 2026-10-29 — Billit retiré : la file garde son historique et reçoit désormais
# les achats de Recommand.eu ; ces tests posent les factures directement.
class BillitInvoiceQueueTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  def invoice(id, direction: "income", number:, date:, excl:, vat:, incl:, paid: false, paid_date: nil,
              kind: "invoice", title: nil, counterparty: nil, counterparty_vat: nil, vat_rate: "21")
    @hub.billit_invoices.create!(
      billit_order_id: id.to_s, direction: direction, order_number: number, kind: kind, title: title,
      counterparty: counterparty, counterparty_vat: counterparty_vat, order_date: Date.parse(date),
      paid: paid, paid_date: paid_date && Date.parse(paid_date), vat_rate: vat_rate,
      amount_excl_vat_cents: excl, vat_cents: vat, total_incl_vat_cents: incl
    )
  end

  # Les factures de l'ancien jeu d'essai Billit : deux ventes, un avoir, deux achats.
  def training = invoice(880011, number: "F2026-014", date: "2026-06-12", excl: 4623, vat: 277, incl: 4900,
                                   paid: true, paid_date: "2026-06-20", title: "Formation jardin-forêt — module 3",
                                   counterparty: "Commune de Yvoir", vat_rate: "6")
  def design = invoice(880012, number: "F2026-015", date: "2026-07-01", excl: 120_000, vat: 25_200, incl: 145_200,
                                title: "Design de jardin-forêt", counterparty: "Ferme du Hayon")
  def credit_note = invoice(880013, number: "N2026-002", date: "2026-07-05", excl: -8264, vat: -1736, incl: -10_000,
                               kind: "credit_note", counterparty: "Commune de Yvoir")
  def proximus = invoice(990021, direction: "cost", number: "PROX-2026-8891", date: "2026-06-28", excl: 8264, vat: 1736,
                                  incl: 10_000, paid: true, paid_date: "2026-07-02", counterparty: "Proximus SA")
  def accountant_user = invoice(990022, direction: "cost", number: "FID-2026-0042", date: "2026-07-08", excl: 45_000, vat: 9450,
                                    incl: 54_450, counterparty: "Fiduciaire Namur SRL")

  test "les montants de la facture sont posés TELS QUELS, jamais recalculés depuis un taux unique" do
    # 49,00 € TTC = 46,23 HT + 2,77 de TVA : aucun taux unique ne le reproduit.
    revenue = training.convert!(nil)
    assert_equal [ 4623, 277, 4900 ], [ revenue.amount_excl_vat_cents, revenue.vat_cents, revenue.total_incl_vat_cents ]

    expense = proximus.convert!(nil)
    assert_equal [ 8264, 1736, 10_000 ], [ expense.amount_excl_vat_cents, expense.vat_cents, expense.total_incl_vat_cents ]
  end

  test "une saisie humaine continue de DÉRIVER ses totaux (preserve_totals n'est pas contagieux)" do
    expense = @hub.expenses.create!(name: "Saisie manuelle", amount_excl_vat_cents: 10_000, vat_rate: "21",
                                    invoice_date: Date.current, expense_type: "services_and_goods")
    assert_equal 2100, expense.vat_cents
    assert_equal 12_100, expense.total_incl_vat_cents
  end

  test "le statut de la pièce suit le paiement de la facture, avec ses dates" do
    paid = training.convert!(nil)
    assert_equal "received", paid.status
    assert_equal Date.new(2026, 6, 20), paid.received_at

    unpaid = design.convert!(nil)
    assert_equal "confirmed", unpaid.status
    assert_nil unpaid.received_at

    assert_equal "paid", proximus.convert!(nil).status
    assert_equal "ready_for_payment", accountant_user.convert!(nil).status
  end

  test "une note de crédit devient une recette NÉGATIVE" do
    credit = credit_note.convert!(nil)
    assert_equal [ -8264, -1736, -10_000 ], [ credit.amount_excl_vat_cents, credit.vat_cents, credit.total_incl_vat_cents ]
    assert_match "Note de crédit", credit.name
  end

  test "le PDF de la facture devient le justificatif de la pièce" do
    invoice = training
    invoice.document.attach(io: StringIO.new("%PDF-1.4 facture"), filename: "F2026-014.pdf", content_type: "application/pdf")
    revenue = invoice.convert!(nil)
    assert revenue.document.attached?
    assert_equal "F2026-014.pdf", revenue.document.filename.to_s
  end

  test "une dépense déjà encodée à la main n'est pas dupliquée : elle est proposée au rattachement" do
    manual = @hub.expenses.create!(name: "Proximus juin (encodée à la main)", supplier: "Proximus SA",
                                   amount_excl_vat_cents: 8264, vat_rate: "21", invoice_date: Date.new(2026, 6, 28),
                                   expense_type: "services_and_goods")
    manual.update_columns(vat_cents: 1736, total_incl_vat_cents: 10_000)

    assert_equal manual, proximus.proposals.first.record
  end

  # Les saisies manuelles de prod ne nomment souvent ni le client ni le numéro
  # (« Acompte pré-projet », PDF Facture_33) : le montant et la date suffisent.
  def manual_revenue(name:, date:, total: 145_200, external_ref: nil)
    @hub.revenues.create!(name: name, amount_excl_vat_cents: total, vat_rate: "exempt",
                          date: date, status: "confirmed", external_ref: external_ref)
  end

  test "une recette manuelle au même montant, à quelques jours près, est proposée au rattachement" do
    manual = manual_revenue(name: "Acompte pré-projet", date: Date.new(2026, 7, 3))
    assert_equal manual, design.candidates.first
  end

  test "une recette manuelle qui cite le numéro de la facture est proposée en premier, même loin en date" do
    near = manual_revenue(name: "Vente proche", date: Date.new(2026, 7, 2))
    cited = manual_revenue(name: "Facture Billit #15 — reprise", date: Date.new(2026, 3, 30))
    assert_equal [ cited, near ], design.candidates
  end

  test "une inscription payée des mois avant la facture est proposée" do
    stripe = manual_revenue(name: "Inscription Stripe — juin", date: Date.new(2026, 3, 2))
    assert_equal [ stripe ], design.candidates
  end

  test "une recette déjà liée à une facture, ou d'un autre montant, n'est jamais proposée" do
    manual_revenue(name: "Autre montant", date: Date.new(2026, 7, 1), total: 1_000)
    @hub.revenues.create!(name: "Liée", amount_excl_vat_cents: 145_200, vat_rate: "exempt",
                          date: Date.new(2026, 7, 1), status: "confirmed", billit_order_id: "777")
    assert_empty design.candidates
  end

  test "rattacher : la recette existante reçoit le PDF et l'identifiant de la facture, ses montants ne bougent pas" do
    stripe = manual_revenue(name: "Inscription Stripe — Journée découverte", date: Date.new(2026, 6, 30))
    stripe.update!(status: "received", received_at: Date.new(2026, 6, 30))
    invoice = design

    assert_no_difference -> { @hub.revenues.count } do
      invoice.attach_to!(stripe, users(:one))
    end

    stripe.reload
    assert_equal "880012", stripe.billit_order_id
    assert_equal "F2026-015", stripe.external_ref
    assert_equal 145_200, stripe.total_incl_vat_cents
    assert_equal "received", stripe.status
    assert_equal "attached", invoice.reload.status
    assert_equal stripe, invoice.revenue
    assert_equal users(:one), invoice.processed_by
    assert_raises(BillitInvoice::AlreadyProcessed) { invoice.convert!(nil) }
  end

  test "rattacher refuse une recette déjà liée à une autre facture, ou d'un autre hub" do
    invoice = design
    taken = @hub.revenues.create!(name: "Liée", amount_excl_vat_cents: 100, vat_rate: "exempt",
                                  date: Date.current, status: "confirmed", billit_order_id: "777")
    assert_raises(BillitInvoice::RevenueTaken) { invoice.attach_to!(taken, nil) }

    foreign = hubs(:catalunya).revenues.create!(name: "Ailleurs", amount_excl_vat_cents: 100, vat_rate: "exempt",
                                                date: Date.current, status: "confirmed")
    assert_raises(ActiveRecord::RecordNotFound) { invoice.attach_to!(foreign, nil) }
    assert invoice.reload.pending?
  end

  test "créer la recette ne reprend pas une référence déjà portée par une autre pièce" do
    manual_revenue(name: "Autre pièce", date: Date.new(2025, 1, 1), total: 1_000, external_ref: "F2026-015")
    revenue = design.convert!(nil)
    assert_nil revenue.external_ref
    assert_equal "880012", revenue.billit_order_id
  end

  test "créer la dépense ne reprend pas une référence déjà portée par une autre pièce" do
    @hub.expenses.create!(name: "Autre pièce", amount_excl_vat_cents: 1_000, vat_rate: "21",
                          invoice_date: Date.new(2025, 1, 1), expense_type: "services_and_goods",
                          external_ref: "PROX-2026-8891")
    expense = proximus.convert!(nil)
    assert_equal "", expense.external_ref
    assert_equal "990021", expense.billit_order_id
  end

  test "les pièces créées sont candidates au rapprochement bancaire (mécanique existante)" do
    expense = accountant_user.convert!(nil) # 544,50 €
    tx = CashAccount.cash_register_for(@hub).transactions.create!(
      amount_cents: -54_450, currency: "EUR", date: Date.new(2026, 7, 10),
      counterpart: "Fiduciaire Namur SRL", source: "manual", status: "unmatched"
    )
    assert_includes tx.reconciliation_candidates, expense
  end

  test "la recette créée d'une facture de vente reçoit son client, retrouvé ou créé avec son n° de TVA" do
    municipality = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune d'Essai")
    revenues = [
      invoice(1, number: "V-1", date: "2026-05-12", excl: 10_000, vat: 2100, incl: 12_100,
                 counterparty: "Commune d'Essai", counterparty_vat: "BE 0412.345.614"),
      invoice(2, number: "V-2", date: "2026-05-12", excl: 10_000, vat: 2100, incl: 12_100,
                 counterparty: "Ferme Essai", counterparty_vat: "BE0800000075"),
      invoice(3, number: "V-3", date: "2026-05-12", excl: 10_000, vat: 2100, incl: 12_100, counterparty: "Paule Essai")
    ].map { _1.convert!(nil) }

    assert_equal municipality, revenues[0].contact
    assert_equal "BE0412345614", municipality.reload.vat_number
    assert_equal "Ferme Essai", revenues[1].contact.organisation_name
    assert_equal "BE0800000075", revenues[1].contact.vat_number
    assert_nil revenues[2].contact, "un particulier sans fiche n'en reçoit pas une"
  end
end
